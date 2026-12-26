const petJsonCap = 262144;
const petArchiveByteCap = 67108864;
const petArchiveExpandedCap = 67108864;
const petArchiveEntryCap = 256;
const petJsonDepthCap = 64;
const petSheetByteCap = 8388608;
const petSheetCountCap = 64;
const petTotalSheetByteCap = 50331648;
const petSheetSideCap = 4096;
const petSheetDecodedCap = 16777216;
const petSheetNameCap = 120;
const petPngMetadataChunkCap = 1048576;
const petPngMetadataTotalCap = 67108864;
class PetValidationException implements Exception {
  const PetValidationException(this.code, [this.path]);
  final String code;
  final String? path;
  @override
  String toString() => 'PetValidationException($code${path == null ? '' : ': $path'})';
}
void requireValid(bool condition, String code, [String? path]) {
  if (!condition) throw PetValidationException(code, path);
}