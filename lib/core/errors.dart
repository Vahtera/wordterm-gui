/// A user-facing problem with a project or an operation on it.
class ProjectException implements Exception {
  const ProjectException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The original project differs from what the session last read or wrote, so
/// a plain save could overwrite changes made outside this app (Nextcloud sync,
/// the terminal Wordterm, ...). Ask the user, then call `Session.forceSave`.
class OriginalChangedException extends ProjectException {
  const OriginalChangedException()
      : super('The original project changed since this working copy was made.');
}

/// An item cannot be moved in the requested direction.
class NoMoveException extends ProjectException {
  const NoMoveException() : super('Cannot move further.');
}
