abstract interface class ProjectSource {
  Future<List<String>> listFiles(String folderPath);

  Future<String> readFileAsText(String filePath);

  Future<String> findProjectJson(String folderPath);
}

class ProjectFileNotFoundException implements Exception {
  const ProjectFileNotFoundException(this.filePath);

  final String filePath;
}
