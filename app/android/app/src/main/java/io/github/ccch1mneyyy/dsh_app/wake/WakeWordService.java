package io.github.ccch1mneyyy.dsh_app.wake;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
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

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/**
 * Always-on offline wake word for 舒布, using the sherpa-onnx KWS model.
 *
 * While the DSH Go activity is on screen the microphone belongs to that app, so this
 * service is paused by MainActivity. When the user leaves the app, it resumes and opens
 * DSH Go's own voice-input entry on the next hit.
 */
public class WakeWordService extends Service {
    private static final String TAG = "ShubuWake";
    private static final int ID = 7301;
    private static final int SAMPLE_RATE = 16000;
    private static final String CHANNEL_ID = "shubu_wake";
    private static final String VOICE_ACTION =
            "io.github.ccch1mneyyy.dsh_app.action.VOICE_INPUT";
    private static final String ENTRY_ACTIVITY =
            "io.github.ccch1mneyyy.dsh_app.shortcuts.EntryActivity";

    private static volatile boolean running;
    private static volatile boolean appActive;
    private static volatile boolean audioBusy;
    private static volatile WakeWordService instance;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Object lock = new Object();
    private volatile boolean paused;
    private volatile boolean stopped;
    private Thread worker;
    private KeywordSpotter kws;
    private OnlineStream stream;
    private File logFile;

    public static boolean isRunning() {
        return running;
    }

    /** MainActivity keeps us paused while its own microphone features are in front. */
    public static void setAppActive(boolean active) {
        appActive = active;
        final WakeWordService s = instance;
        if (s == null) return;
        s.handler.post(() -> {
            if (active) s.pauseNow();
            else s.resumeNow();
        });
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
        if (appActive || audioBusy) return;
        if (paused) log("resume");
        paused = false;
        synchronized (lock) {
            lock.notifyAll();
        }
    }

    @Override
    public void onCreate() {
        super.onCreate();
        instance = this;
        running = true;
        logFile = new File(getFilesDir(), "shubu-wake.log");
        log("service create");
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
        paused = appActive || audioBusy;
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
                .setContentText("说「小布小布」或「舒布」")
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
            File dir = prepareModelFiles();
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
                stopSelf();
                return;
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
            cfg.setMaxActivePaths(4);
            cfg.setKeywordsScore(1.5f);
            cfg.setKeywordsThreshold(0.25f);
            cfg.setNumTrailingBlanks(2);

            log("loading KWS model...");
            kws = new KeywordSpotter(null, cfg);
            log("KWS model loaded");

            short[] buffer = new short[1600];
            float[] samples = new float[1600];

            while (!stopped) {
                synchronized (lock) {
                    while (paused && !stopped) {
                        try { lock.wait(); } catch (InterruptedException ignored) {}
                    }
                }
                if (stopped) break;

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
                    while (!stopped && !paused) {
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

    private void onWakeDetected() {
        pauseNow();
        log("wake word detected; opening DSH Go voice input");
        try {
            Intent i = new Intent();
            i.setClassName(getPackageName(), ENTRY_ACTIVITY);
            i.setAction(VOICE_ACTION);
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(i);
        } catch (Throwable t) {
            log("start voice failed: " + t);
        }
        handler.postDelayed(() -> {
            if (!appActive) resumeNow();
        }, 20000);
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
        // Refresh the bundled wake words on every start so an update takes effect.
        File keywords = new File(dir, "keywords.txt");
        try (InputStream in = getAssets().open("wake/keywords.txt");
             FileOutputStream out = new FileOutputStream(keywords)) {
            byte[] buf = new byte[4096];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
        }
        return dir;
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
