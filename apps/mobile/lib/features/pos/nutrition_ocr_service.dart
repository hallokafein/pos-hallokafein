import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

/// Returns the raw OCR rows of a photographed nutrition label.
typedef NutritionLabelReader = Future<List<String>> Function();

/// Photographs a nutrition label and recognises its rows on the device; the
/// image never leaves the phone.
class NutritionOcrService {
  const NutritionOcrService({this.picker});

  final ImagePicker? picker;

  Future<List<String>> readLabelLines() async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      throw UnsupportedError('Nutrition label scanning needs a camera');
    }
    final photo = await (picker ?? ImagePicker()).pickImage(
      source: ImageSource.camera,
      imageQuality: 90,
    );
    if (photo == null) return const [];
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final recognised =
          await recognizer.processImage(InputImage.fromFilePath(photo.path));
      return recognised.text
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList(growable: false);
    } finally {
      await recognizer.close();
    }
  }
}

/// Overridden in widget tests so the form never opens a real camera.
final nutritionLabelReaderProvider = Provider<NutritionLabelReader>(
  (ref) => const NutritionOcrService().readLabelLines,
);
