import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../models/models.dart';

class PortableProjectBackup {
  const PortableProjectBackup(this.project, this.photos);
  final MeasureProject project;
  final Map<String, Uint8List> photos;

  Future<MeasureProject> importAsCopy(String newId, Directory documents) async {
    final copy = ProjectBackupService.importAsCopy(project, newId);
    final directory = Directory('${documents.path}/zamer_photos/$newId');
    await directory.create(recursive: true);
    var serial = 0;

    // Revision snapshots can also contain room photo references.
    // Restore their files too, not just the newest live floor.
    final allFloors = <FloorPlan>[
      ...copy.floors,
      for (final revision in copy.revisions) ...revision.floors,
    ];
    for (final floor in allFloors) {
      for (final paths in floor.mediaLists) {
        for (var i = 0; i < paths.length; i++) {
          final name = paths[i];

          final data = photos[name];
          if (data == null)
            throw const FormatException('Фото отсутствует в копии');
          final ext = name.endsWith('.m4a')?'m4a':name.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
          final file = File('${directory.path}/photo-${serial++}.$ext');
          await file.writeAsBytes(data, flush: true);
          paths[i] = file.path;
        }
      }
    }
    return copy;
  }
}

/// Portable, versioned project backup. PDF exports are presentation only;
/// this format retains editable geometry, materials, electrical work and notes.
class ProjectBackupService {
  static const format = 'ru.zamer.project';
  static const version = 1;
  static const maxBytes = 20 * 1024 * 1024;
  static const portableVersion = 2;
  static const maxPortableBytes = 100 * 1024 * 1024;

  static String encode(MeasureProject project) =>
      const JsonEncoder.withIndent('  ').convert({
        'format': format,
        'version': version,
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'project': project.toJson(),
      });

  static MeasureProject decode(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const FormatException(
        'Размер файла вне допустимого диапазона (до 20 МБ)',
      );
    }
    try {
      final root = jsonDecode(utf8.decode(bytes, allowMalformed: false));
      if (root is! Map ||
          root['format'] != format ||
          root['version'] != version) {
        throw const FormatException(
          'Это не поддерживаемая копия проекта «Замер»',
        );
      }
      final data = Map<String, dynamic>.from(root['project'] as Map);
      final project = MeasureProject.fromJson(data);
      if (project.id.isEmpty ||
          project.name.trim().isEmpty ||
          project.floors.isEmpty) {
        throw const FormatException('В копии отсутствует объект или этаж');
      }
      for (final floor in project.floors) {
        final nodeIds = floor.nodes.map((node) => node.id).toSet();
        if (floor.id.isEmpty ||
            floor.walls.any(
              (wall) =>
                  !nodeIds.contains(wall.startNodeId) ||
                  !nodeIds.contains(wall.endNodeId),
            )) {
          throw const FormatException('В копии повреждены связи стен и точек');
        }
      }
      return project;
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('Не удалось прочитать копию проекта');
    }
  }

  /// ZIP v2 stores photos by element, so imported paths do not refer to the old
  /// phone. Missing pictures stop export instead of producing a false backup.
  static Future<Uint8List> encodePortable(MeasureProject project) async {
    final data = project.toJson();
    // Flatten live floors + saved revision floors in the SAME order
    // in both JSON data and the typed project to keep photo slots aligned.
    final modelFloors = <FloorPlan>[
      ...project.floors,
      for (final revision in project.revisions) ...revision.floors,
    ];
    final dataFloors = <Map>[
      for (final item in (data['floors'] as List)) item as Map,
      for (final revision in (data['revisions'] as List))
        for (final item in ((revision as Map)['floors'] as List))
          item as Map,
    ];
    final archive = Archive();
    var total = 0;
    var count = 0;
    int uncompressed=0;
    final packed=<String,String>{};
    // Keep distinct editable paths on disk, share identical media only in ZIP.
    final unique=<(int,String),List<(String,Uint8List)>>{};
    for (var f = 0; f < modelFloors.length; f++) {
      final dataFloor = dataFloors[f];
      final targets = <List>[
        for (final room in dataFloor['roomMetas'] as List) room['photoPaths'] as List,
        for (final files in (dataFloor['attachments'] as Map? ?? const {}).values)
          files['photoPaths'] as List,
        for (final files in (dataFloor['attachments'] as Map? ?? const {}).values)
          if(files['audio']!=null)files['audio'] as List,
      ];
      final sources = modelFloors[f].mediaLists.toList();
      for (var r = 0; r < sources.length; r++) {
        final paths = sources[r];
        final savedPaths = targets[r];
        for (var i = 0; i < paths.length; i++) {
          final file = File(paths[i]);
          if(!await file.exists())throw FormatException('Не найдено вложение: ${paths[i]}');
          final size=await file.length();
          uncompressed+=size;
          if(uncompressed>maxPortableBytes)throw const FormatException('Превышен размер восстановления');
          final cached=packed[paths[i]];
          if(cached!=null){savedPaths[i]=cached;continue;}

          if(size>16*1024*1024)throw const FormatException('Вложение превышает 16 МБ');
          final ext = paths[i].endsWith('.m4a')?'m4a':paths[i].toLowerCase().endsWith('.png') ? 'png' : 'jpg';
          final data=await file.readAsBytes();
          if(data.length!=size)throw const FormatException('Вложение изменилось при экспорте');
          final bucket=unique[(size,ext)]??=[];
          final previous=bucket.where((item)=>listEquals(item.$2,data)).firstOrNull;
          if(previous!=null){
            savedPaths[i]=packed[paths[i]]=previous.$1;
            continue;
          }
          total+=size;
          if(total>75*1024*1024 || ++count>300) {
            throw const FormatException('Для копии слишком много вложений');
          }
          final name = 'photos/$f-$r-$i.$ext';
          bucket.add((name,data));
          archive.add(ArchiveFile.bytes(name,data));
          savedPaths[i] = name;packed[paths[i]]=name;
        }
      }
    }
    final manifest = utf8.encode(jsonEncode({
          'format': format,
          'version': portableVersion,
          'exportedAt': DateTime.now().toUtc().toIso8601String(),
          'project': data,
        }));
    if (manifest.length > maxBytes) {
      throw const FormatException('Данные проекта превышают 20 МБ. Удалите лишние версии.');
    }
    archive.add(ArchiveFile.bytes('project.json', manifest));
    final bytes = ZipEncoder().encodeBytes(archive);
    if (bytes.length > maxPortableBytes) {
      throw const FormatException('Размер копии превышает 100 МБ');
    }
    return bytes;
  }

  static PortableProjectBackup decodePortable(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > maxPortableBytes) {
      throw const FormatException('Размер копии вне диапазона (до 100 МБ)');
    }
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      if (archive.length > 301) {
        throw const FormatException('Слишком много файлов в копии');
      }
      final entries = <String, ArchiveFile>{};
      var total = 0;
      for (final file in archive) {
        if (!file.isFile ||
            file.isSymbolicLink ||
            (file.name != 'project.json' &&
                !RegExp(
                  r'^photos/[0-9]+-[0-9]+-[0-9]+\.(jpg|png|m4a)$',
                ).hasMatch(file.name))) {
          throw const FormatException('Недопустимый файл в копии');
        }
        total += file.size;
        if (file.size > 20 * 1024 * 1024 ||
            total > maxPortableBytes ||
            entries.containsKey(file.name)) {
          throw const FormatException('Повреждена структура копии');
        }
        entries[file.name] = file;
      }
      final manifest = entries['project.json']?.readBytes();
      if (manifest == null) throw const FormatException('Нет проекта в копии');
      final root = jsonDecode(utf8.decode(manifest, allowMalformed: false));
      if (root is! Map ||
          root['format'] != format ||
          root['version'] != portableVersion) {
        throw const FormatException('Неизвестная версия копии');
      }
      final project = MeasureProject.fromJson(
        Map<String, dynamic>.from(root['project'] as Map),
      );
      final photos = <String, Uint8List>{};
      final expected = <String>{};
      int bytesToRestore=0;
      final allFloors = <FloorPlan>[
        ...project.floors,
        for (final revision in project.revisions) ...revision.floors,
      ];
      for (final floor in allFloors) {
        final ids = floor.nodes.map((e) => e.id).toSet();
        if (floor.walls.any(
          (w) => !ids.contains(w.startNodeId) || !ids.contains(w.endNodeId),
        )) {
          throw const FormatException('В копии повреждены связи стен');
        }
        for (final paths in floor.mediaLists) {
          for (final name in paths) {
            if (!name.startsWith('photos/') ||
                !entries.containsKey(name)) {
              throw const FormatException('Нарушены привязки фотографий');
            }
            bytesToRestore+=entries[name]!.size;
            if(bytesToRestore>maxPortableBytes)throw const FormatException('Превышен размер восстановления');
            if(expected.add(name))photos[name] = entries[name]!.readBytes()!;
          }
        }
      }
      if (project.id.isEmpty ||
          project.floors.isEmpty ||
          entries.length != expected.length + 1) {
        throw const FormatException('В копии отсутствуют данные проекта');
      }
      return PortableProjectBackup(project, photos);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('Не удалось прочитать архив проекта');
    }
  }

  static MeasureProject importAsCopy(MeasureProject project, String newId) {
    final data = project.toJson();
    data['id'] = newId;
    data['name'] = '${project.name} (копия)';
    return MeasureProject.fromJson(data);
  }
}
