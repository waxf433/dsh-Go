package io.github.ccch1mneyyy.dsh_app.wake;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.util.Log;

import com.k2fsa.sherpa.onnx.FeatureConfig;
import com.k2fsa.sherpa.onnx.KeywordSpotter;
import com.k2fsa.sherpa.onnx.KeywordSpotterConfig;
import com.k2fsa.sherpa.onnx.KeywordSpotterResult;
import com.k2fsa.sherpa.onnx.OnlineModelConfig;
import com.k2fsa.sherpa.onnx.OnlineStream;
import com.k2fsa.sherpa.onnx.OnlineTransducerModelConfig;

import io.github.ccch1mneyyy.dsh_app.voice.VoiceCaptionOverlay;
import io.github.ccch1mneyyy.dsh_app.voice.VoiceWakePlugin;

import net.sourceforge.pinyin4j.PinyinHelper;
import net.sourceforge.pinyin4j.format.HanyuPinyinCaseType;
import net.sourceforge.pinyin4j.format.HanyuPinyinOutputFormat;
import net.sourceforge.pinyin4j.format.HanyuPinyinToneType;
import net.sourceforge.pinyin4j.format.HanyuPinyinVCharType;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * Always-on offline wake word for 舒布, using the sherpa-onnx KWS model.
 * The built-in word is 舒布; the user's custom words are added from the
 * app's settings and converted from Chinese pinyin to the model's tokens.
 *
 * It also listens while DSH Go is in front: the app's own microphones mark audioBusy
 * through MicArbiter and pause it for as long as they record. Otherwise the next hit
 * starts DSH Go's headless voice assistant, inside the app or outside it.
 */
public class WakeWordService extends Service {
    private static final String TAG = "ShubuWake";
    private static final int ID = 7301;
    private static final int SAMPLE_RATE = 16000;
    private static final String CHANNEL_ID = "shubu_wake";
    private static final long VOICE_START_TIMEOUT_MS = 60000L;
    private static final String PREFS_NAME = "FlutterSharedPreferences";
    private static final String CUSTOM_KEY = "flutter.shubu_wake_words";
    private static final String[] INITIALS = {
            "zh", "ch", "sh", "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h",
            "j", "q", "x", "r", "z", "c", "s", "y", "w"
    };

    private static volatile boolean running;
    private static volatile boolean audioBusy;
    private static volatile WakeWordService instance;

    private volatile boolean reloadWords;
    private SharedPreferences.OnSharedPreferenceChangeListener wordsListener;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable wakeStartFallback = () -> {
        if (!VoiceWakePlugin.isActive() || VoiceWakePlugin.isStarted()) return;
        log("voice did not start in time; resuming wake word");
        VoiceWakePlugin.cancelPending();
        VoiceCaptionOverlay.hide(this);
        resumeNow();
    };
    private final Object lock = new Object();
    private volatile boolean paused;
    private volatile boolean stopped;
    private Thread worker;
    private KeywordSpotter kws;
    private OnlineStream stream;
    private File logFile;
    private volatile String loadedCustomWords = "";

    public static boolean isRunning() {
        return running;
    }

    /** Any of DSH Go's own microphones is active (dictation, voice call, floating pet). */
    public static void setAudioBusy(boolean busy) {
        audioBusy = busy;
        final WakeWordService s = instance;
        if (s == null) return;
        s.handler.post(() -> {
            if (busy) s.pauseNow();
            else s.resumeNow();
        });
    }

    private void pauseNow() {
        if (!paused) log("pause");
        paused = true;
        synchronized (lock) {
            lock.notifyAll();
        }
    }

    private void resumeNow() {
        if (audioBusy) return;
        if (paused) log("resume");
        paused = false;
        synchronized (lock) {
            lock.notifyAll();
        }
    }

    /** The headless voice session ended (or gave up); listen for the wake word again. */
    public static void resumeAfterVoice() {
        final WakeWordService s = instance;
        if (s == null) return;
        s.handler.post(s::resumeNow);
    }

    @Override
    public void onCreate() {
        super.onCreate();
        instance = this;
        running = true;
        logFile = new File(getFilesDir(), "shubu-wake.log");
        log("service create");
        SharedPreferences wordsPrefs = getSharedPreferences(PREFS_NAME, MODE_PRIVATE);
        wordsListener = (sp, key) -> {
            if (CUSTOM_KEY.equals(key)) reloadWords = true;
        };
        wordsPrefs.registerOnSharedPreferenceChangeListener(wordsListener);
        if (!startAsForeground()) {
            stopSelf();
            return;
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO)
                != PackageManager.PERMISSION_GRANTED) {
            log("no RECORD_AUDIO permission");
            stopSelf();
            return;
        }
        paused = audioBusy;
        worker = new Thread(this::runLoop, "shubu-kws");
        worker.setDaemon(true);
        worker.start();
    }

    private boolean startAsForeground() {
        NotificationManager nm = getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel(CHANNEL_ID, "舒布语音唤醒",
                NotificationManager.IMPORTANCE_LOW));
        Notification.Builder b = new Notification.Builder(this, CHANNEL_ID)
                .setContentTitle("舒布在听唤醒词")
                .setContentText("说「舒布」或自定义唤醒词")
                .setSmallIcon(android.R.drawable.ic_btn_speak_now)
                .setOngoing(true);
        Intent open = getPackageManager().getLaunchIntentForPackage(getPackageName());
        if (open != null) {
            b.setContentIntent(PendingIntent.getActivity(this, 0, open,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        }
        Notification n = b.build();
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE);
            } else {
                startForeground(ID, n);
            }
            return true;
        } catch (Exception e) {
            log("startForeground failed: " + e);
            return false;
        }
    }

    private void runLoop() {
        try {
            loadedCustomWords = readCustomWords();
            File dir = prepareModelFiles();
            kws = createKws(dir);
            if (kws == null) {
                stopSelf();
                return;
            }

            short[] buffer = new short[1600];
            float[] samples = new float[1600];

            while (!stopped) {
                synchronized (lock) {
                    while (paused && !stopped) {
                        try { lock.wait(); } catch (InterruptedException ignored) {}
                    }
                }
                if (stopped) break;

                // Pick up custom wake-word edits here: the prefs listener flags
                // the loop, and a pause also lands at this point before reopening.
                String nowCustomWords = readCustomWords();
                if (!nowCustomWords.equals(loadedCustomWords)) {
                    log("custom wake words changed; reloading KWS");
                    loadedCustomWords = nowCustomWords;
                    if (kws != null) {
                        try { kws.release(); } catch (Exception ignored) {}
                        kws = null;
                    }
                    dir = prepareModelFiles();
                    kws = createKws(dir);
                    if (kws == null) {
                        stopSelf();
                        return;
                    }
                }
                reloadWords = false;

                log("opening AudioRecord");
                AndroidRec rec = openRecorder();
                if (rec == null) {
                    log("AudioRecord init failed");
                    sleepQuiet(1000);
                    continue;
                }
                stream = kws.createStream("");
                try {
                    rec.audio.startRecording();
                    log("recording started");
                    boolean detected = false;
                    while (!stopped && !paused && !reloadWords) {
                        int n = rec.audio.read(buffer, 0, buffer.length);
                        if (n <= 0) continue;
                        for (int i = 0; i < n; i++) samples[i] = buffer[i] / 32768.0f;
                        stream.acceptWaveform(samples, SAMPLE_RATE);
                        while (!stopped && !paused && kws.isReady(stream)) {
                            kws.decode(stream);
                            KeywordSpotterResult r = kws.getResult(stream);
                            String kw = r == null ? "" : r.getKeyword();
                            if (kw != null && !kw.isEmpty()) {
                                log("detected: " + kw);
                                kws.reset(stream);
                                detected = true;
                                break;
                            }
                        }
                        if (detected) break;
                    }
                    if (detected) onWakeDetected();
                } catch (Exception e) {
                    log("read loop error: " + e);
                } finally {
                    try { stream.release(); } catch (Exception ignored) {}
                    stream = null;
                    try {
                        if (rec.audio.getRecordingState() == AudioRecord.RECORDSTATE_RECORDING) {
                            rec.audio.stop();
                        }
                    } catch (Exception ignored) {}
                    try { rec.audio.release(); } catch (Exception ignored) {}
                }
                if (paused) {
                    synchronized (lock) {
                        while (paused && !stopped) {
                            try { lock.wait(); } catch (InterruptedException ignored) {}
                        }
                    }
                }
            }
        } catch (Throwable t) {
            log("runLoop fatal: " + t);
            stopSelf();
        } finally {
            if (kws != null) {
                try { kws.release(); } catch (Exception ignored) {}
                kws = null;
            }
        }
    }

    private KeywordSpotter createKws(File dir) {
        try {
            String enc = null, dec = null, join = null, tokens = null, keywords = null;
            File[] files = dir.listFiles();
            if (files != null) {
                for (File f : files) {
                    String n = f.getName();
                    if (n.startsWith("encoder") && n.endsWith(".onnx")) {
                        if (enc == null || (n.contains(".int8.") && !enc.contains(".int8."))) {
                            enc = f.getAbsolutePath();
                        }
                    } else if (n.startsWith("decoder") && n.endsWith(".onnx")) {
                        dec = f.getAbsolutePath();
                    } else if (n.startsWith("joiner") && n.endsWith(".onnx")) {
                        if (join == null || (n.contains(".int8.") && !join.contains(".int8."))) {
                            join = f.getAbsolutePath();
                        }
                    } else if (n.equals("tokens.txt")) {
                        tokens = f.getAbsolutePath();
                    } else if (n.equals("keywords.txt")) {
                        keywords = f.getAbsolutePath();
                    }
                }
            }
            if (enc == null || dec == null || join == null || tokens == null || keywords == null) {
                log("model files missing: " + dir);
                return null;
            }

            FeatureConfig feat = new FeatureConfig();
            feat.setSampleRate(SAMPLE_RATE);
            feat.setFeatureDim(80);
            feat.setDither(0.0f);

            OnlineTransducerModelConfig tr = new OnlineTransducerModelConfig();
            tr.setEncoder(enc);
            tr.setDecoder(dec);
            tr.setJoiner(join);

            OnlineModelConfig mc = new OnlineModelConfig();
            mc.setTransducer(tr);
            mc.setTokens(tokens);
            mc.setNumThreads(2);
            mc.setProvider("cpu");
            mc.setModelType("zipformer2");
            mc.setDebug(false);

            KeywordSpotterConfig cfg = new KeywordSpotterConfig();
            cfg.setFeatConfig(feat);
            cfg.setModelConfig(mc);
            cfg.setKeywordsFile(keywords);
            cfg.setMaxActivePaths(8);
            cfg.setKeywordsScore(1.5f);
            cfg.setKeywordsThreshold(0.25f);
            cfg.setNumTrailingBlanks(2);

            log("loading KWS model...");
            KeywordSpotter spotter = new KeywordSpotter(null, cfg);
            log("KWS model loaded");
            return spotter;
        } catch (Throwable t) {
            log("createKws fatal: " + t);
            return null;
        }
    }

    private void onWakeDetected() {
        pauseNow();
        log("wake word detected; starting headless voice");
        handler.removeCallbacks(wakeStartFallback);
        try {
            VoiceWakePlugin.wake(this);
        } catch (Throwable t) {
            log("wake failed: " + t);
        }
        handler.postDelayed(wakeStartFallback, VOICE_START_TIMEOUT_MS);
    }

    private static final class AndroidRec {
        final AudioRecord audio;
        AndroidRec(AudioRecord a) { this.audio = a; }
    }

    private AndroidRec openRecorder() {
        try {
            int min = AudioRecord.getMinBufferSize(SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT);
            if (min <= 0) min = SAMPLE_RATE;
            AudioRecord a = new AudioRecord(MediaRecorder.AudioSource.MIC, SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, min * 2);
            if (a.getState() != AudioRecord.STATE_INITIALIZED) {
                a.release();
                return null;
            }
            return new AndroidRec(a);
        } catch (Exception e) {
            log("openRecorder: " + e);
            return null;
        }
    }

    private static void sleepQuiet(long ms) {
        try { Thread.sleep(ms); } catch (InterruptedException ignored) {}
    }

    private File prepareModelFiles() throws Exception {
        File dir = new File(getFilesDir(), "wake_kws");
        if (!dir.exists()) dir.mkdirs();
        String[] assets = getAssets().list("wake");
        if (assets == null) assets = new String[0];
        boolean needCopy = false;
        for (String a : assets) {
            File f = new File(dir, a);
            if (!f.exists() || f.length() == 0) {
                needCopy = true;
                break;
            }
        }
        if (needCopy) {
            byte[] buf = new byte[65536];
            for (String a : assets) {
                File f = new File(dir, a);
                try (InputStream in = getAssets().open("wake/" + a);
                     FileOutputStream out = new FileOutputStream(f)) {
                    int n;
                    while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                }
            }
            log("copied " + assets.length + " asset files");
        }
        writeKeywords(dir);
        return dir;
    }

    private String readCustomWords() {
        try {
            SharedPreferences prefs = getSharedPreferences(PREFS_NAME, MODE_PRIVATE);
            String value = prefs.getString(CUSTOM_KEY, "");
            return value == null ? "" : value;
        } catch (Exception e) {
            log("read custom wake words failed: " + e);
            return "";
        }
    }

    /**
     * Writes the built-in 舒布 keyword plus the user's custom words to the
     * sherpa-onnx keywords.txt. Custom words are converted from Chinese to the
     * pinyin initial/final tokens the KWS model was trained on.
     */
    private void writeKeywords(File dir) {
        try {
            Set<String> tokens = loadTokenSet(new File(dir, "tokens.txt"));
            LinkedHashSet<String> lines = new LinkedHashSet<>();
            try (BufferedReader in = new BufferedReader(
                    new InputStreamReader(getAssets().open("wake/keywords.txt"), StandardCharsets.UTF_8))) {
                String line;
                while ((line = in.readLine()) != null) {
                    line = line.trim();
                    if (!line.isEmpty()) lines.add(line);
                }
            }
            int added = 0;
            String custom = readCustomWords();
            if (!custom.isEmpty()) {
                for (String entry : custom.split("\\r?\\n")) {
                    String phrase = entry.trim();
                    if (phrase.isEmpty()) continue;
                    String line = customKeywordLine(phrase, tokens);
                    if (line == null) {
                        log("custom wake word skipped (unsupported pinyin): " + phrase);
                        continue;
                    }
                    if (lines.add(line)) added++;
                }
            }
            File keywords = new File(dir, "keywords.txt");
            try (OutputStreamWriter out = new OutputStreamWriter(
                    new FileOutputStream(keywords), StandardCharsets.UTF_8)) {
                for (String line : lines) out.write(line + "\n");
            }
            log("keywords refreshed: " + lines.size() + " total, " + added + " custom");
        } catch (Throwable t) {
            log("writeKeywords failed: " + t);
        }
    }

    private Set<String> loadTokenSet(File file) {
        Set<String> tokens = new LinkedHashSet<>();
        try (BufferedReader in = new BufferedReader(
                new InputStreamReader(new java.io.FileInputStream(file), StandardCharsets.UTF_8))) {
            String line;
            while ((line = in.readLine()) != null) {
                line = line.trim();
                if (line.isEmpty()) continue;
                int space = line.indexOf(' ');
                tokens.add(space < 0 ? line : line.substring(0, space));
            }
        } catch (Throwable t) {
            log("load tokens failed: " + t);
        }
        return tokens;
    }

    private String customKeywordLine(String phrase, Set<String> tokens) {
        String clean = phrase.trim();
        if (clean.isEmpty() || clean.length() > 12) return null;
        HanyuPinyinOutputFormat format = new HanyuPinyinOutputFormat();
        format.setToneType(HanyuPinyinToneType.WITH_TONE_MARK);
        format.setVCharType(HanyuPinyinVCharType.WITH_U_UNICODE);
        format.setCaseType(HanyuPinyinCaseType.LOWERCASE);

        List<String> parts = new ArrayList<>();
        for (int i = 0; i < clean.length(); i++) {
            char c = clean.charAt(i);
            if (Character.isWhitespace(c)) continue;
            if (Character.UnicodeScript.of(c) != Character.UnicodeScript.HAN) return null;
            String[] readings;
            try {
                readings = PinyinHelper.toHanyuPinyinStringArray(c, format);
            } catch (Exception e) {
                return null;
            }
            if (readings == null || readings.length == 0) return null;
            String pinyin = normalizeThirdTone(readings[0]);
            String initial = "";
            for (String candidate : INITIALS) {
                if (pinyin.startsWith(candidate)) {
                    initial = candidate;
                    break;
                }
            }
            String fin = pinyin.substring(initial.length());
            if (!initial.isEmpty()) {
                if (!tokens.contains(initial)) return null;
                parts.add(initial);
            }
            if (fin.isEmpty() || !tokens.contains(fin)) return null;
            parts.add(fin);
        }
        if (parts.isEmpty()) return null;
        String label = clean.replaceAll("\\s+", "").replace("@", "");
        if (label.isEmpty()) return null;
        return String.join(" ", parts) + " @" + label;
    }

    /** pinyin4j 2.5.1 writes third tone with breve; the KWS tokens use caron. */
    private static String normalizeThirdTone(String s) {
        return s.replace('\u0103', '\u01ce') // ă -> ǎ
                .replace('\u0115', '\u011b') // ĕ -> ě
                .replace('\u012d', '\u01d0') // ĭ -> ǐ
                .replace('\u014f', '\u01d2') // ŏ -> ǒ
                .replace('\u016d', '\u01d4'); // ŭ -> ǔ
    }

    private void log(String msg) {
        try {
            SimpleDateFormat f = new SimpleDateFormat("MM-dd HH:mm:ss", Locale.US);
            String line = f.format(new Date()) + " " + msg + "\n";
            try (FileOutputStream out = new FileOutputStream(logFile, true)) {
                out.write(line.getBytes(StandardCharsets.UTF_8));
            }
        } catch (Exception ignored) {}
        try {
            Log.i(TAG, msg);
        } catch (Throwable ignored) {}
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && intent.getBooleanExtra("test_wake", false)) {
            log("test_wake intent");
            handler.post(this::onWakeDetected);
        }
        return START_STICKY;
    }

    @Override
    public void onDestroy() {
        stopped = true;
        paused = false;
        if (wordsListener != null) {
            getSharedPreferences(PREFS_NAME, MODE_PRIVATE).unregisterOnSharedPreferenceChangeListener(wordsListener);
            wordsListener = null;
        }
        handler.removeCallbacks(wakeStartFallback);
        synchronized (lock) {
            lock.notifyAll();
        }
        if (worker != null) {
            worker.interrupt();
            worker = null;
        }
        if (instance == this) instance = null;
        running = false;
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
