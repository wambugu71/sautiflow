import 'dart:typed_data';

class TrackMetadata {
  final String artist;

  /// Embedded artwork or the online track's thumbnail. Never a folder image.
  final Uint8List? trackArtwork;
  final Uint8List? folderArtwork;

  /// Other surfaces, such as system media controls, can use folder artwork.
  Uint8List? get albumArt => trackArtwork ?? folderArtwork;
  final double? replayGainTrack;
  final double? replayGainAlbum;
  final String? artistId;
  final String? title;
  final String? album;
  const TrackMetadata(this.artist, this.trackArtwork,
      {this.folderArtwork,
      this.replayGainTrack,
      this.replayGainAlbum,
      this.artistId,
      this.title,
      this.album});
}
