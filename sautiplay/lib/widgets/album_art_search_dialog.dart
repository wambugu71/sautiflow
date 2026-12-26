import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../services/lyrics_service.dart';
import '../services/track_artwork_service.dart';

class AlbumArtSearchDialog extends StatefulWidget {
  const AlbumArtSearchDialog({
    super.key,
    required this.title,
    required this.artist,
    required this.search,
  });

  final String title;
  final String artist;
  final Future<List<CoverMatch>> Function(String query) search;

  Future<Uint8List?> show(BuildContext context,
      {required bool Function() isCurrent}) async {
    final bytes = await showDialog<Uint8List>(
      context: context,
      builder: (_) => this,
    );
    if (bytes == null || !context.mounted) return null;
    if (isCurrent()) return bytes;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Song changed. Cover not applied.')),
    );
    return null;
  }

  @override
  State<AlbumArtSearchDialog> createState() => _AlbumArtSearchDialogState();
}

class _AlbumArtSearchDialogState extends State<AlbumArtSearchDialog> {
  late final TextEditingController _query;
  List<CoverMatch> _results = const [];
  String? _message;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // A local track without tags can have its full path as the artist.
    final artist = widget.artist.trim();
    final fallback = artist.contains(r'\') ||
        artist.startsWith('/') ||
        artist.contains('://') ||
        const {
          'Local File',
          'Cached Stream',
          'Online Stream',
          'Offline Download'
        }.contains(artist);
    final name =
        LyricsService.instance.cleanTrackTitle(widget.title.split('?').first);
    final performer =
        fallback ? null : LyricsService.instance.cleanArtistName(artist);
    _query = TextEditingController(
        text: [name, if (performer != null) performer].join(' ').trim());
    _search();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_busy) return;
    final query = _query.text.trim();
    setState(() {
      _results = const [];
      _message = query.isEmpty ? 'Enter a song title or artist.' : null;
      _busy = query.isNotEmpty;
    });
    if (query.isEmpty) return;
    try {
      final results = await widget.search(query);
      if (!mounted) return;
      _results = results;
      if (results.isEmpty) _message = 'No covers found. Try another search.';
    } on SocketException {
      _message = 'Connect to the internet and try again.';
    } catch (_) {
      _message = 'Could not reach YouTube Music. Try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Find album art'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                labelText: 'Search YouTube Music',
                suffixIcon: IconButton(
                  tooltip: 'Search',
                  icon: const Icon(Icons.search_rounded),
                  onPressed: _busy ? null : _search,
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_busy) const LinearProgressIndicator(),
            if (_message != null) Text(_message!),
            if (_results.isNotEmpty)
              const Text('Tap a cover to save it for this song.'),
            for (final match in _results)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(match.bytes,
                      width: 56,
                      height: 56,
                      cacheWidth: 180,
                      fit: BoxFit.cover),
                ),
                title: Text(match.title,
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(match.artist,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: const Icon(Icons.download_rounded),
                onTap: () => Navigator.pop(context, match.bytes),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
