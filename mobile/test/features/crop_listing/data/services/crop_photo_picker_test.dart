import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/features/crop_listing/data/services/crop_photo_picker.dart';

import '../../../../helpers/crop_photo_fixtures.dart';

class _MockImagePicker extends Mock implements ImagePicker {}

void main() {
  late _MockImagePicker picker;

  setUpAll(() => registerFallbackValue(ImageSource.camera));

  setUp(() {
    picker = _MockImagePicker();
    when(
      () => picker.pickImage(
        source: any(named: 'source'),
        maxWidth: any(named: 'maxWidth'),
        maxHeight: any(named: 'maxHeight'),
        imageQuality: any(named: 'imageQuality'),
        requestFullMetadata: any(named: 'requestFullMetadata'),
      ),
    ).thenAnswer((_) async => XFile.fromData(onePixelPng, name: 'crop.png'));
  });

  test('a picked photo becomes a draft', () async {
    final result =
        await CropPhotoPicker(picker: picker, newId: () => 'p1').takePhoto();

    expect(result.issue, isNull);
    expect(result.photos.single.photoId, 'p1');
  });

  // The pick's own await covers turning the files into drafts: a failure
  // there is a failed pick, not an error thrown at the screen.
  test('a failure while making the drafts is a failed pick', () async {
    final camera = await CropPhotoPicker(
      picker: picker,
      newId: () => throw StateError('no id'),
    ).takePhoto();
    final gallery = await CropPhotoPicker(
      picker: picker,
      newId: () => throw StateError('no id'),
    ).chooseFromGallery(limit: 1);

    for (final result in [camera, gallery]) {
      expect(result.photos, isEmpty);
      expect(result.issue, CropPhotoPickIssue.failed);
    }
  });
}
