import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dsh_app/pets/pet_pack.dart';
import 'package:dsh_app/pets/pet_pack_validator.dart';
import 'package:dsh_app/pets/shimeji_pet_converter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;

Uint8List zipFiles(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach((name, data) => archive.add(ArchiveFile.bytes(name, data)));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Uint8List png({int r = 0, int g = 128, int b = 255}) {
  final canvas = image.Image(width: 4, height: 6, numChannels: 4);
  image.fillRect(canvas, x1: 0, y1: 0, x2: 3, y2: 5, color: image.ColorRgba8(r, g, b, 255));
  return Uint8List.fromList(image.encodePng(canvas));
}

Uint8List xml(String body) => Uint8List.fromList(utf8.encode(body));

Map<String, List<int>> standardFiles({String root = 'img/Role/'}) => {
  '${root}shime1.png': png(r: 240),
  '${root}shime2.png': png(g: 200),
  'conf/actions.xml': xml('''
    <Mascot><ActionList>
      <Action Name="Stand" Type="Stay"><Animation><Pose Image="/shime1.png" ImageAnchor="2,5" Velocity="0,0" Duration="25"/></Animation></Action>
      <Action Name="Walk" Type="Move" Loop="true"><Animation>
        <Pose Image="/shime2.png" ImageAnchor="2,5" Velocity="-1,0" Duration="3"/>
        <Pose Image="/shime1.png" ImageAnchor="2,5" Velocity="-1,0" Duration="7"/>
      </Animation></Action>
      <Action Name="Pinched" Type="Animate"><Animation Loop="false"><Pose Image="/shime2.png" ImageAnchor="2,5" Duration="4"/></Animation></Action>
      <Action Name="UnknownMood" Type="Animate"><Animation><Pose Image="/shime1.png" Duration="5"/></Animation></Action>
    </ActionList></Mascot>
  '''),
  'conf/behaviors.xml': xml(
    '<Mascot><ActionList><Behavior Name="Idle"> <NextBehavior Name="Stand"/></Behavior></ActionList></Mascot>',
  ),
  'conf/info.xml': xml(
    '<Mascot><Info><Name>Example role</Name><Author>Author</Author><License>CC0</License></Info></Mascot>',
  ),
};

Matcher rejected([String? code]) => throwsA(
  code == null
      ? isA<PetValidationException>()
      : isA<PetValidationException>().having((error) => error.code, 'code', code),
);

void main() {
  test('imports one Shimeji-ee role; preserves authored order, ticks and loops', () {
    final archive = PetArchive.read(zipFiles(standardFiles()));
    expect(ShimejiPetConverter.hasManifest(archive), isTrue);
    final result = ShimejiPetConverter.convert(archive);
    final pack = result.validated.pack;

    expect(pack.name, 'Example role');
    expect(pack.author, 'Author');
    expect(pack.animations['Stand']!.frames.single.ms, 1000);
    expect(pack.animations['Walk']!.frames.map((frame) => frame.ms), [120, 280]);
    expect(pack.animations['Walk']!.loop, isTrue);
    expect(pack.animations['Pinched']!.loop, isFalse);
    expect(pack.roamAnim, 'Walk');
    expect(pack.roamFacing, PetFacing.left);
    expect(pack.reaction('drag')!.name, 'Pinched');
    expect(pack.idles.map((entry) => entry.anim), contains('UnknownMood'));
    expect(result.mappedActionCount, 3);
    expect(result.unmappedActionNames, ['UnknownMood']);
    expect(result.warnings, contains('unmapped-actions-in-idle-pool'));
    expect(result.validated.sheets, hasLength(1));
    expect(result.validated.dropped, isEmpty);
  });

  test('imports an unconfigured single-role image directory as static idle', () {
    final result = ShimejiPetConverter.convertArchive(zipFiles({'Role/shime12.png': png(r: 80)}));
    expect(result.validated.pack.name, 'Role');
    expect(result.validated.pack.states['idle'], ['Idle']);
    expect(result.validated.pack.animations['Idle']!.frames.single.ms, 1000);
    expect(result.warnings, contains('no-authored-actions'));
    expect(
      ShimejiPetConverter.hasManifest(
        PetArchive.read(
          zipFiles({
            'note.txt': [1],
          }),
        ),
      ),
      isFalse,
    );
  });

  test('imports .mascot ZIP root XML and role artwork without evaluating pose directives', () {
    final files = {
      'img/shime1.png': png(r: 160),
      'img/shime2.png': png(g: 180),
      'actions.xml': xml('''
        <Mascot><ActionList>
          <Action Name="Stand" Type="Stay"><Animation><Pose Image="/shime1.png" Duration="1"/></Animation></Action>
          <Action Name="Sleep" Type="Animate"><Animation><Pose Image="/shime2.png" Duration="2"/></Animation></Action>
        </ActionList><ActionList>
          <Action Name="Sleepy Behavior" Type="Sequence">
            <ActionReference Name="Sleep" Duration="\${File.readAsStringSync('/etc/passwd')}"/>
            <ActionReference Name="Stand"/>
          </Action>
        </ActionList></Mascot>
      '''),
      'behaviors.xml': xml('<Mascot><Behavior Name="Idle" Action="Stand"/></Mascot>'),
      'metadata.json': utf8.encode('{"name":"Mascot","author":"Person"}'),
    };
    final result = ShimejiPetConverter.convertArchive(zipFiles(files));
    expect(result.validated.pack.name, 'Mascot');
    expect(result.validated.pack.animations['Sleepy Behavior']!.frames.map((f) => f.i).length, 2);
    expect(result.warnings, contains('behavior-rules-not-imported'));
    expect(result.validated.dropped, isEmpty);
  });

  test('rejects extra roles and DTD/entity indirection', () {
    final roles = {...standardFiles(), ...standardFiles(root: 'img/Other/')};
    expect(() => ShimejiPetConverter.convertArchive(zipFiles(roles)), rejected('shimeji-role'));

    final files = standardFiles();
    files['conf/actions.xml'] = xml('<!DOCTYPE x [<!ENTITY file SYSTEM "file:///etc/passwd">]><Mascot>&file;</Mascot>');
    expect(() => ShimejiPetConverter.convertArchive(zipFiles(files)), rejected('shimeji-xml-unsupported'));
  });

  test('rejects traversal and absent image references', () {
    final files = standardFiles();
    files['conf/actions.xml'] = xml(
      '<Mascot><Action Name="Stand"><Animation><Pose Image="/../../outside.png" Duration="1"/></Animation></Action></Mascot>',
    );
    expect(() => ShimejiPetConverter.convertArchive(zipFiles(files)), rejected('shimeji-frame-reference'));

    files['conf/actions.xml'] = xml(
      '<Mascot><Action Name="Stand"><Animation><Pose Image="/shime99.png" Duration="1"/></Animation></Action></Mascot>',
    );
    expect(() => ShimejiPetConverter.convertArchive(zipFiles(files)), rejected('sheet-missing'));
  });

  test('bounds track loops and requires an authored idle when tracks exist', () {
    final files = standardFiles();
    files['conf/actions.xml'] = xml(
      '<Mascot>${List.generate(193, (i) => '<Action Name="A$i"><Animation><Pose Image="/shime1.png"/></Animation></Action>').join()}</Mascot>',
    );
    expect(() => ShimejiPetConverter.convertArchive(zipFiles(files)), rejected('shimeji-action-limit'));
  });
}
