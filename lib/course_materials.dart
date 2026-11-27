// Copyright (C) 2026 Tobias Bucci
// Copyright (C) 2026 Laurin Feichter
//
// This file is part of digitales_register.
//
// digitales_register is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// digitales_register is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with digitales_register.  If not, see <http://www.gnu.org/licenses/>.

/// The course materials ("Lernmaterialien") teachers upload to the register.
///
/// Taken over from the fork by Tobias Bucci (#38), slimmed down: the register
/// lists them per class and subject (`api/courseContent/getCourse`), and the
/// pairs are found in the calendar's answer.
library;

import 'package:dr/util.dart';

class CourseMaterialSource {
  const CourseMaterialSource({
    required this.classId,
    required this.className,
    required this.subjectId,
    required this.subjectName,
  });

  final int classId;
  final String className;
  final int subjectId;
  final String subjectName;

  String get key => "$classId|$subjectId";
}

/// The class/subject pairs anywhere in a calendar or lesson answer. The
/// register uses both nested (`subject.id`) and flat (`subjectId`) forms.
List<CourseMaterialSource> courseMaterialSourcesIn(dynamic root) {
  final sources = <String, CourseMaterialSource>{};

  void visit(dynamic value) {
    if (value is Map) {
      final map = value;
      final lessonLike = map["lesson"] is Map ? map["lesson"] as Map : map;
      final subject =
          lessonLike["subject"] is Map ? lessonLike["subject"] as Map : null;
      final classObject = lessonLike["class"] is Map
          ? lessonLike["class"] as Map
          : lessonLike["schoolClass"] is Map
              ? lessonLike["schoolClass"] as Map
              : null;
      final classId =
          getInt(lessonLike["classId"]) ?? getInt(classObject?["id"]);
      final subjectId =
          getInt(lessonLike["subjectId"]) ?? getInt(subject?["id"]);
      if (classId != null && subjectId != null) {
        sources.putIfAbsent(
          "$classId|$subjectId",
          () => CourseMaterialSource(
            classId: classId,
            className: getString(lessonLike["className"]) ??
                getString(classObject?["name"]) ??
                "",
            subjectId: subjectId,
            subjectName: getString(lessonLike["subjectName"]) ??
                getString(subject?["name"]) ??
                "",
          ),
        );
      }
      for (final child in map.values) {
        if (child is Map || child is List) visit(child);
      }
    } else if (value is List) {
      for (final child in value) {
        visit(child);
      }
    }
  }

  if (root != null) visit(root);
  return sources.values.toList()
    ..sort((a, b) => a.subjectName.compareTo(b.subjectName));
}

class CourseMaterialCourse {
  const CourseMaterialCourse({
    required this.id,
    required this.title,
    required this.source,
    required this.topics,
  });

  final int id;
  final String title;
  final CourseMaterialSource source;
  final List<CourseMaterialTopic> topics;

  int get entryCount =>
      topics.fold<int>(0, (sum, topic) => sum + topic.entries.length);

  factory CourseMaterialCourse.fromJson(Map json, CourseMaterialSource source) {
    final course = json["course"] is Map ? json["course"] as Map : null;
    final topics = (getList(json["topics"]) ?? const <dynamic>[])
        .whereType<Map>()
        .map(CourseMaterialTopic.fromJson)
        .where((topic) => topic.entries.isNotEmpty)
        .toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    return CourseMaterialCourse(
      id: getInt(json["id"]) ?? getInt(course?["id"]) ?? 0,
      title: getString(course?["title"]) ?? "",
      source: source,
      topics: topics,
    );
  }
}

class CourseMaterialTopic {
  const CourseMaterialTopic({
    required this.id,
    required this.title,
    required this.number,
    required this.entries,
  });

  final int id;
  final String title;
  final int number;
  final List<CourseMaterialEntry> entries;

  String get displayTitle => number > 0 ? "$number. $title" : title;

  factory CourseMaterialTopic.fromJson(Map json) {
    final entries = (getList(json["entries"]) ?? const <dynamic>[])
        .whereType<Map>()
        .map(CourseMaterialEntry.fromJson)
        .where((entry) => !entry.hidden)
        .toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    return CourseMaterialTopic(
      id: getInt(json["id"]) ?? 0,
      title: getString(json["title"]) ?? "",
      number: getInt(json["number"]) ?? 0,
      entries: entries,
    );
  }
}

class CourseMaterialEntry {
  const CourseMaterialEntry({
    required this.id,
    required this.courseContentId,
    required this.title,
    required this.type,
    required this.link,
    required this.file,
    required this.originalName,
    required this.hidden,
    required this.number,
    required this.lastModified,
  });

  final int id;
  final int courseContentId;
  final String title;
  final String type;
  final String? link;
  final String? file;
  final String originalName;
  final bool hidden;
  final int number;
  final String lastModified;

  bool get _hasFile => file?.trim().isNotEmpty ?? false;

  /// Opens in the browser instead of being downloaded.
  bool get isLink => type == "link" || (!_hasFile && linkTarget != null);

  String? get linkTarget {
    if (_hasFile && type != "link") return null;
    final typed = link?.trim();
    if (typed != null && typed.isNotEmpty) return typed;
    final match = RegExp(r"https?://\S+").firstMatch(title);
    return match?.group(0);
  }

  String get displayTitle {
    if (title.trim().isNotEmpty) return title;
    return linkTarget ?? originalName;
  }

  /// The name of the saved copy; changes with the document's revision, since
  /// schools replace a file without changing its id or name.
  String get uniqueName {
    final name = originalName.isNotEmpty ? originalName : file ?? "$title.bin";
    final revision = lastModified.replaceAll(RegExp(r"[^0-9]"), "");
    return "course_${courseContentId}_${id}_${revision}_$name";
  }

  factory CourseMaterialEntry.fromJson(Map json) {
    return CourseMaterialEntry(
      id: getInt(json["id"]) ?? 0,
      courseContentId: getInt(json["courseContentId"]) ?? 0,
      title: getString(json["title"]) ?? "",
      type: getString(json["type"]) ?? "",
      link: getString(json["link"]),
      file: getString(json["file"]),
      originalName: getString(json["originalName"]) ?? "",
      hidden: (getInt(json["hidden"]) ?? 0) != 0,
      number: getInt(json["number"]) ?? 0,
      lastModified: getString(json["lastmodified"]) ?? "",
    );
  }
}

/// Whether [bytes] look like a document rather than the register's login
/// page or an error page.
bool looksLikeDocument(List<int> bytes, String? contentType, String fileName) {
  if (bytes.isEmpty) return false;
  final wantsHtml = fileName.toLowerCase().endsWith(".html") ||
      fileName.toLowerCase().endsWith(".htm");
  if (wantsHtml) return true;
  final type = (contentType ?? "").toLowerCase();
  if (type.contains("application/json")) return false;
  final head = String.fromCharCodes(bytes.take(256)).toLowerCase().trimLeft();
  if (head.startsWith("<!doctype html") || head.startsWith("<html")) {
    return false;
  }
  if (head.startsWith("{") && head.contains("error")) return false;
  return true;
}
