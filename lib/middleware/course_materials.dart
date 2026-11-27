part of 'middleware.dart';

// Course materials (#38, from the fork by Tobias Bucci): finding the courses,
// loading them, and downloading their files.

/// Every course with materials, or null when the register could not be
/// reached at all.
Future<List<CourseMaterialCourse>?> loadCourseMaterials() async {
  if (!await wrapper.ensureLoggedIn()) return null;
  final sources = <String, CourseMaterialSource>{};
  var reached = false;
  final monday = toMonday(now);
  // The current week may be a holiday without lessons, so look around it.
  for (final offset in const [0, -7, 7, -14, 14, -28]) {
    final dynamic response = await wrapper.send(
      "api/calendar/student",
      args: {
        "startDate":
            DateFormat("yyyy-MM-dd").format(monday.add(Duration(days: offset))),
      },
    );
    if (response != null) reached = true;
    for (final source in courseMaterialSourcesIn(response)) {
      sources.putIfAbsent(source.key, () => source);
    }
    if (sources.length >= 3) break;
  }
  if (!reached) return null;

  final courses = <CourseMaterialCourse>[];
  final seen = <int>{};
  for (final source in sources.values) {
    final dynamic response = await wrapper.send(
      "api/courseContent/getCourse",
      args: {"classId": source.classId, "subjectId": source.subjectId},
    );
    final map = getMap(response);
    if (map == null) continue;
    final course = CourseMaterialCourse.fromJson(map, source);
    if (course.entryCount == 0 || !seen.add(course.id)) continue;
    courses.add(course);
  }
  courses.sort((a, b) => a.source.subjectName.compareTo(b.source.subjectName));
  return courses;
}

/// Index into [_courseDownloadCandidates] that delivered a document last.
int? _workingCourseCandidate;

/// The register's download address for course files is not documented; these
/// are the forms seen in the wild, tried in turn (as the fork does).
List<(String, Map<String, dynamic>)> _courseDownloadCandidates(
    CourseMaterialEntry entry) {
  final base = wrapper.baseAddress;
  final file = entry.file;
  return [
    (
      "${base}courseContent/downloadEntry",
      {"course": entry.courseContentId, "entry": entry.id}
    ),
    (
      "${base}api/courseContent/courseContentDownloadEntry",
      {"courseContentId": entry.courseContentId, "entryId": entry.id}
    ),
    (
      "${base}api/courseContent/courseContentDownloadEntry",
      {"parentId": entry.courseContentId, "submissionId": entry.id}
    ),
    ("${base}api/courseContent/downloadEntry", {"entryId": entry.id}),
    (
      "${base}courseContent/download",
      {"course": entry.courseContentId, "entry": entry.id}
    ),
    (
      "${base}api/courseContent/download",
      {"course": entry.courseContentId, "entry": entry.id}
    ),
    (
      "${base}api/courseContent/downloadFile",
      {"courseContentId": entry.courseContentId, "entryId": entry.id}
    ),
    if (file != null) ("${base}api/courseContent/downloadFile", {"file": file}),
    if (file != null)
      (
        "${base}courseContent/downloadFile/${Uri.encodeComponent(file)}",
        <String, dynamic>{}
      ),
  ];
}

Future<List<int>?> _tryCourseDownload(
    String url, Map<String, dynamic> parameters, String fileName,
    {required bool post}) async {
  try {
    final response = post
        ? await wrapper.dio.post<List<int>>(url,
            data: parameters,
            options: dio.Options(responseType: dio.ResponseType.bytes))
        : await wrapper.dio.get<List<int>>(url,
            queryParameters: parameters,
            options: dio.Options(responseType: dio.ResponseType.bytes));
    final bytes = response.data ?? const <int>[];
    if (response.statusCode != 200) return null;
    return looksLikeDocument(
            bytes, response.headers.value("content-type"), fileName)
        ? bytes
        : null;
  } catch (e) {
    log("course material candidate failed: $url");
    return null;
  }
}

/// Opens [entry]: a link in the browser, a file after downloading it once.
Future<bool> openCourseMaterial(CourseMaterialEntry entry) async {
  if (entry.isLink) {
    final target = entry.linkTarget;
    final uri = target == null ? null : Uri.tryParse(target);
    if (uri == null || !(uri.scheme == "http" || uri.scheme == "https")) {
      return false;
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
  if (await canOpenFile(entry.uniqueName)) {
    await openFile(entry.uniqueName);
    return true;
  }
  if (!await wrapper.ensureLoggedIn()) return false;
  final candidates = _courseDownloadCandidates(entry);
  final order = [
    if (_workingCourseCandidate != null &&
        _workingCourseCandidate! < candidates.length)
      _workingCourseCandidate!,
    for (var i = 0; i < candidates.length; i++)
      if (i != _workingCourseCandidate) i,
  ];
  for (final index in order) {
    final (url, parameters) = candidates[index];
    final bytes = await _tryCourseDownload(url, parameters, entry.uniqueName,
            post: false) ??
        await _tryCourseDownload(url, parameters, entry.uniqueName, post: true);
    if (bytes == null) continue;
    _workingCourseCandidate = index;
    final file = await _attachmentFile(entry.uniqueName);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    await openFile(entry.uniqueName);
    return true;
  }
  return false;
}
