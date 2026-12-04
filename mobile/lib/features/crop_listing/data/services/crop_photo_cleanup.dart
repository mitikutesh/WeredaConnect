import 'package:flutter/foundation.dart';
import 'package:isar/isar.dart';

import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/features/crop_listing/data/services/crop_photo_file_store.dart';

/// FUP-488: deletes the photo files of crop listings whose rows left the
/// phone (a refused create, a listing the server deleted or no longer lets
/// this farmer read, a marketplace row dropped by the crop pull), so a
/// removed listing does not keep its photos in the app's storage. Mobile
/// only (Isar and files); web keeps no photo files.
class CropPhotoCleanup {
  final Isar _isar;
  final CropPhotoFileStore _files;

  CropPhotoCleanup({required Isar isar, CropPhotoFileStore? files})
      : _isar = isar,
        _files = files ?? CropPhotoFileStore();

  /// Deletes the photo files kept for [listingIds] that no crop listing row
  /// points at. Called after the write that removed their rows. A row that
  /// is there again keeps the files it points at (a pull or a create in
  /// between); one that came back without them, as the server's copy of
  /// another user's listing does, loses them. Never throws: a file left
  /// behind only costs storage, and one listing that fails does not stop
  /// the rest.
  Future<void> afterRemoval(Iterable<String> listingIds) async {
    final ids = listingIds.toSet();
    if (ids.isEmpty) return;
    final List<String> withFiles;
    final Set<String> inUse;
    try {
      withFiles = await _files.listingsWithPhotos(ids);
      if (withFiles.isEmpty) return;
      inUse = await _pathsInUse();
    } on Object catch (e) {
      debugPrint('[CropPhotoCleanup] photo files not read: $e');
      return;
    }
    for (final listingId in withFiles) {
      try {
        await _files.deleteListing(listingId, keep: inUse);
      } on Object catch (e) {
        debugPrint('[CropPhotoCleanup] photo files of $listingId kept: $e');
      }
    }
  }

  /// The photo files the phone's crop listing rows point at.
  Future<Set<String>> _pathsInUse() async {
    final rows = await _isar.cropListings
        .filter()
        .photosElement((photo) => photo.localPathIsNotNull())
        .findAll();
    return {
      for (final row in rows)
        for (final photo in row.photos)
          if (photo.localPath case final path?) path,
    };
  }
}
