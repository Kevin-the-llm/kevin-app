// Files for Kevin to read: PDFs, documents, tables and text. Android picks and
// reads them (PhoneFiles.kt), and the chat server takes the words out. They go
// only to the home server.
import 'package:flutter/services.dart';

import 'photo.dart';

const _phone = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// A file that is ready to send.
class Document {
  Document(this.name, this.type, this.bytes);
  final String name;
  final String type;
  final Uint8List bytes;

  bool get isPdf => type == 'application/pdf';
}

/// What came from the file picker or the Share menu. A picture among the files
/// is a [Photo]. [problems] says in words which files Kevin can't take.
class PickedFiles {
  const PickedFiles({
    this.photos = const [],
    this.documents = const [],
    this.problems = const [],
  });
  final List<Photo> photos;
  final List<Document> documents;
  final List<String> problems;
}

/// The kinds of files the chat server can take the words out of, by the end of
/// their name. It can't read old Word files or PowerPoint.
const _typeOfEnding = {
  'pdf': 'application/pdf',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'xls': 'application/vnd.ms-excel',
  'odt': 'application/vnd.oasis.opendocument.text',
  'ods': 'application/vnd.oasis.opendocument.spreadsheet',
  'txt': 'text/plain',
  'log': 'text/plain',
  'md': 'text/markdown',
  'csv': 'text/csv',
  'tsv': 'text/tab-separated-values',
  'html': 'text/html',
  'htm': 'text/html',
  'ics': 'text/calendar',
  'eml': 'message/rfc822',
  'json': 'application/json',
  'xml': 'application/xml',
  'yaml': 'application/yaml',
  'yml': 'application/yaml',
};

/// The type to send a file with, or null when Kevin can't read it. The name
/// decides first: Android often calls a file only "some bytes".
String? readableType(String name, String typeFromAndroid) {
  final ending = name.split('.').last.toLowerCase();
  final known = _typeOfEnding[ending];
  if (known != null) return known;
  if (_typeOfEnding.containsValue(typeFromAndroid)) return typeFromAndroid;
  // Any other text, like a program, is read as plain words.
  if (typeFromAndroid.startsWith('text/')) return 'text/plain';
  return null;
}

/// Opens the phone's file picker. Nothing in it when the person stopped.
Future<PickedFiles> pickFiles() async {
  final Object? answer;
  try {
    answer = await _phone.invokeMethod<Object>('files');
  } on PlatformException {
    return const PickedFiles(problems: ['The files could not be opened.']);
  } on MissingPluginException {
    return const PickedFiles(problems: ['Files work only on the phone.']);
  }
  if (answer is! Map) return const PickedFiles();
  if (answer['error'] == 'missing') {
    return const PickedFiles(
      problems: ['This phone has no app to pick files.'],
    );
  }
  return filesFrom(answer['files']);
}

/// The list of files from Android, sorted into what Kevin can take and not.
PickedFiles filesFrom(Object? list) {
  final photos = <Photo>[];
  final documents = <Document>[];
  final problems = <String>[];
  for (final file in list is List ? list : const []) {
    if (file is! Map) continue;
    final name = _shownName(file['name']);
    if (file['photo'] != null) {
      try {
        photos.add(photoFrom(file['photo'])!);
      } on PhotoProblem catch (problem) {
        problems.add(problem.message);
      }
      continue;
    }
    final problem = _problemWith(file, name);
    if (problem != null) {
      problems.add(problem);
      continue;
    }
    final type = readableType(name, '${file['type']}')!;
    documents.add(Document(name, type, file['bytes'] as Uint8List));
  }
  return PickedFiles(photos: photos, documents: documents, problems: problems);
}

String _shownName(Object? name) {
  if (name is! String || name.trim().isEmpty) return 'file';
  return name.trim();
}

/// Why Kevin can't take this file, in words for the person, or null.
String? _problemWith(Map<dynamic, dynamic> file, String name) {
  if (file['error'] == 'too_big') return '$name is too big for Kevin.';
  final bytes = file['bytes'];
  if (bytes is! Uint8List) return '$name could not be opened.';
  if (bytes.isEmpty) return '$name is empty.';
  if (readableType(name, '${file['type']}') == null) {
    return 'Kevin can\'t read this kind of file: $name';
  }
  return null;
}

/// The pages of a PDF as photos, and how many pages it has in all.
class PdfPages {
  PdfPages(this.photos, this.pageCount);
  final List<Photo> photos;
  final int pageCount;
}

/// The first [most] pages of [pdf] as photos, for a scan: a PDF with no words
/// in it. Null when the phone can't draw them.
Future<PdfPages?> pdfPages(Document pdf, {required int most}) async {
  final Object? answer;
  try {
    answer = await _phone.invokeMethod<Object>('pdfPages', {
      'pdf': pdf.bytes,
      'most': most,
    });
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
  if (answer is! Map || answer['photos'] is! List) return null;
  final photos = photosFrom(answer);
  return PdfPages(photos, answer['pages'] as int? ?? photos.length);
}
