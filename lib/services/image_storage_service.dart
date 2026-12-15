
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class ImageStorageService {
  ImageStorageService._();

  static final ImageStorageService instance = ImageStorageService._();

  /// Copies a scanned document into permanent app storage.
  /// Returns the permanent path that should be saved in SQLite.
  Future<String> saveImage(String sourcePath) async {
    final sourceFile = File(sourcePath);

    if (!await sourceFile.exists()) {
      throw FileSystemException(
        'The scanned document image could not be found.',
        sourcePath,
      );
    }

    final appDirectory = await getApplicationDocumentsDirectory();
    final imagesDirectory = Directory(
      p.join(appDirectory.path, 'reminder_images'),
    );

    if (!await imagesDirectory.exists()) {
      await imagesDirectory.create(recursive: true);
    }

    var extension = p.extension(sourcePath).toLowerCase();
    if (extension.isEmpty) {
      extension = '.jpg';
    }

    final fileName =
        'reminder_${DateTime.now().microsecondsSinceEpoch}$extension';

    final destinationPath = p.join(imagesDirectory.path, fileName);

    await sourceFile.copy(destinationPath);

    return destinationPath;
  }

  /// Deletes a copied image if its reminder was not saved.
  Future<void> deleteImage(String imagePath) async {
    final file = File(imagePath);

    if (await file.exists()) {
      await file.delete();
    }
  }
}
