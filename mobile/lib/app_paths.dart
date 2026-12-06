// iPhone gives the app a new private folder address (…/Application/<NEW-ID>/Documents) after every update or
// reinstall, while the files inside move with it. Projects saved full paths, so after a TestFlight update a photo
// looked "missing" even though it was still there. [fixPath] re-points any saved path under an old Documents
// folder to the current one; it is applied whenever a saved project, editor project or video is loaded.
String? _docs;

/// Set once at startup to the current Documents folder.
void setDocumentsDir(String path) => _docs = path.endsWith('/') ? path.substring(0, path.length - 1) : path;

String fixPath(String path) {
  final d = _docs;
  if (d == null || path.startsWith('$d/')) return path;
  final i = path.indexOf('/Documents/');
  if (i < 0 || !path.contains('/Application/')) return path; // only iOS app-container paths
  return '$d${path.substring(i + '/Documents'.length)}';
}

String? fixPathOrNull(String? path) => path == null ? null : fixPath(path);
