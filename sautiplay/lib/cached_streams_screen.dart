import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:flutter_m3shapes_extended/flutter_m3shapes_extended.dart';
import 'package:share_plus/share_plus.dart';

import 'album_detail_screen.dart'; // for TrackInfo
import 'models/cached_stream_item.dart';
import 'models/local_song_item.dart';
import 'services/app_theme_service.dart';
import 'services/cached_stream_service.dart';
import 'services/m3u_playlist_service.dart';
import 'widgets/local_album_art.dart';
import 'widgets/music_info_dialog.dart';
import 'widgets/song_options_menu.dart';

enum TrackViewMode {
  list('Standard List', Icons.view_list_rounded),
  compact('Compact List', Icons.format_list_bulleted_rounded),
  grid('Grid View', Icons.grid_view_rounded);

  const TrackViewMode(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum CachedStreamsTab {
  tracks('Tracks', Icons.music_note_rounded),
  albums('Albums', Icons.album_rounded);

  const CachedStreamsTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class CachedAlbum {
  final String title;
  final String? albumId;
  final String artist;
  final String? thumbnailUrl;
  final List<CachedStreamItem> tracks;
  final int totalSizeBytes;
  final DateTime lastModified;

  CachedAlbum({
    required this.title,
    this.albumId,
    required this.artist,
    this.thumbnailUrl,
    required this.tracks,
    required this.totalSizeBytes,
    required this.lastModified,
  });
}

class CachedStreamsScreen extends StatefulWidget {
  final Future<void> Function(List<CachedStreamItem> tracks, {int initialIndex})
      onPlayTracks;
  final Function(TrackInfo track)? onQueueTrack;

  const CachedStreamsScreen({
    super.key,
    required this.onPlayTracks,
    this.onQueueTrack,
  });

  @override
  State<CachedStreamsScreen> createState() => _CachedStreamsScreenState();
}

class _CachedStreamsScreenState extends State<CachedStreamsScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  String _searchQuery = '';
  String _sortBy = 'Date Added'; // 'Date Added', 'Name (A-Z)', 'Size (Largest)'
  TrackViewMode _trackViewMode = TrackViewMode.list;
  CachedStreamsTab _activeTab = CachedStreamsTab.tracks;

  bool _isSelectionMode = false;
  final Set<String> _selectedTrackPaths = {};
  List<SavedM3uPlaylist> _m3uPlaylists = [];

  Color get _bgDark => context.bgDark;
  Color get _surfaceColor => context.cardDark;
  Color get _primary => context.primaryColor;
  Color get _textPrimary => context.textPrimary;
  Color get _textDark => context.textMuted;
  Color get _outline => context.outlineColor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        CachedStreamService.instance.refreshCache();
      }
    });
    _loadM3uPlaylists();
  }

  Future<void> _loadM3uPlaylists() async {
    try {
      final playlists = await M3uPlaylistService.instance.loadPlaylists();
      if (mounted) {
        setState(() => _m3uPlaylists = playlists);
      }
    } catch (e) {
      debugPrint('[CachedStreams] Error loading playlists: $e');
    }
  }

  void _toggleSelectionMode(bool enable) {
    setState(() {
      _isSelectionMode = enable;
      if (!enable) {
        _selectedTrackPaths.clear();
      }
    });
  }

  void _toggleTrackSelection(String path) {
    setState(() {
      if (_selectedTrackPaths.contains(path)) {
        _selectedTrackPaths.remove(path);
        if (_selectedTrackPaths.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedTrackPaths.add(path);
      }
    });
  }

  void _selectAllTracks(List<CachedStreamItem> items) {
    setState(() {
      _selectedTrackPaths.addAll(items.map((s) => s.filePath));
    });
  }

  void _deselectAllTracks() {
    setState(() {
      _selectedTrackPaths.clear();
    });
  }

  void _playSelectedTracks(List<CachedStreamItem> allTracks,
      {bool shuffle = false}) {
    if (_selectedTrackPaths.isEmpty) return;
    final selected = allTracks
        .where((t) => _selectedTrackPaths.contains(t.filePath))
        .toList();
    if (selected.isEmpty) return;

    if (shuffle) {
      selected.shuffle();
    }
    _toggleSelectionMode(false);
    _playAndPop(selected, initialIndex: 0);
  }

  void _queueSelectedTracks(List<CachedStreamItem> allTracks) {
    if (_selectedTrackPaths.isEmpty) return;
    final selected = allTracks
        .where((t) => _selectedTrackPaths.contains(t.filePath))
        .toList();
    if (selected.isEmpty) return;

    for (final track in selected) {
      final trackInfo = TrackInfo(
        videoId: track.filePath,
        title: track.title,
        artist: track.artist.isNotEmpty ? track.artist : 'Online Stream',
        thumbnailUrl: track.thumbnailUrl,
        durationSeconds: track.durationSeconds,
      );
      widget.onQueueTrack?.call(trackInfo);
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
            'Added ${selected.length} track${selected.length == 1 ? '' : 's'} to Queue'),
        duration: const Duration(seconds: 2),
      ),
    );
    _toggleSelectionMode(false);
  }

  Future<void> _shareSelectedTracks(List<CachedStreamItem> allTracks) async {
    if (_selectedTrackPaths.isEmpty) return;
    final selected = allTracks
        .where((t) => _selectedTrackPaths.contains(t.filePath))
        .toList();
    if (selected.isEmpty) return;

    final xfiles = <XFile>[];
    for (final t in selected) {
      if (File(t.filePath).existsSync()) {
        xfiles.add(XFile(t.filePath));
      }
    }

    if (xfiles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No local audio files found for selected tracks')),
      );
      return;
    }

    try {
      await Share.shareXFiles(
        xfiles,
        text:
            'Shared ${xfiles.length} cached track${xfiles.length == 1 ? '' : 's'} from SautiPlay',
      );
    } catch (e) {
      debugPrint('[CachedStreams] Error sharing files: $e');
    }
    _toggleSelectionMode(false);
  }

  Future<void> _deleteSelectedTracks(List<CachedStreamItem> allTracks) async {
    final count = _selectedTrackPaths.length;
    if (count == 0) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Delete $count Cached Track${count > 1 ? 's' : ''}?',
          style: TextStyle(color: _textPrimary, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'This will remove $count selected audio file${count > 1 ? 's' : ''} from your offline cache. They will re-cache when streamed again.',
          style: TextStyle(color: _textDark, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TextStyle(color: _textDark)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('Delete $count File${count > 1 ? 's' : ''}'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    final pathsToDelete = List<String>.from(_selectedTrackPaths);
    int deleted = 0;
    for (final path in pathsToDelete) {
      await CachedStreamService.instance.removeCachedStream(path);
      deleted++;
    }

    _toggleSelectionMode(false);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text('Deleted $deleted cached track${deleted == 1 ? '' : 's'}.'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _showAddToPlaylistSheet({
    List<CachedStreamItem>? explicitTracks,
    required List<CachedStreamItem> allTracks,
  }) async {
    final tracksToAdd = explicitTracks ??
        allTracks
            .where((t) => _selectedTrackPaths.contains(t.filePath))
            .toList();

    if (tracksToAdd.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No tracks selected to add.')),
      );
      return;
    }

    final songsToAdd = tracksToAdd
        .map((track) => LocalSongItem(
              path: track.filePath,
              title: track.title,
              artist: track.artist.isNotEmpty ? track.artist : 'Online Stream',
              album: (track.album != null && track.album!.isNotEmpty)
                  ? track.album!
                  : 'Cached Streams',
              sizeBytes: track.fileSizeBytes,
              lastModified: track.cachedAt,
            ))
        .toList();

    await _loadM3uPlaylists();
    if (!mounted) return;

    final isMobile = MediaQuery.of(context).size.width < 600;
    final primaryColor = _primary;
    final textPrimary = _textPrimary;
    final textDark = _textDark;
    final cardDark = _surfaceColor;

    final sheetContent = Material(
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 450),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.playlist_add_rounded,
                        color: primaryColor, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Add to Playlist (${songsToAdd.length} track${songsToAdd.length == 1 ? '' : 's'})',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.1)),
              const SizedBox(height: 6),
              // Create New Playlist Option
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Material(
                  color: primaryColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      Navigator.of(context).pop();
                      await _createNewPlaylistDialog(songsToAdd);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: primaryColor.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.add_rounded,
                                color: primaryColor, size: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'New Playlist',
                                  style: TextStyle(
                                    color: textPrimary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Create a new playlist from selected songs',
                                  style:
                                      TextStyle(color: textDark, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.arrow_forward_ios_rounded,
                              color: primaryColor, size: 16),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (_m3uPlaylists.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Text(
                    'EXISTING PLAYLISTS',
                    style: TextStyle(
                      color: textDark.withValues(alpha: 0.8),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                    ),
                  ),
                ),
                ...List.generate(_m3uPlaylists.length, (idx) {
                  final pl = _m3uPlaylists[idx];
                  return Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                    child: Material(
                      color: cardDark,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          Navigator.of(context).pop();
                          final updated = await M3uPlaylistService.instance
                              .addTracksToPlaylist(
                            playlistId: pl.id,
                            tracks: songsToAdd,
                          );
                          if (updated != null) {
                            await _loadM3uPlaylists();
                            _toggleSelectionMode(false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                      'Added ${songsToAdd.length} tracks to "${pl.name}"'),
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                            }
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: primaryColor.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Icon(
                                  Icons.queue_music_rounded,
                                  color: primaryColor,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      pl.name,
                                      style: TextStyle(
                                        color: textPrimary,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${pl.tracks.length} track${pl.tracks.length == 1 ? '' : 's'}',
                                      style: TextStyle(
                                          color: textDark, fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.add_circle_outline_rounded,
                                  color: primaryColor, size: 22),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
    );

    if (isMobile) {
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: _surfaceColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: sheetContent,
          ),
        ),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: _surfaceColor,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Text(
            'Add to Playlist',
            style: TextStyle(color: textPrimary, fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: 440,
            child: sheetContent,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Cancel', style: TextStyle(color: textDark)),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _createNewPlaylistDialog(List<LocalSongItem> songsToAdd) async {
    final controller = TextEditingController(
      text: 'Cached Playlist ${_m3uPlaylists.length + 1}',
    );
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Create Playlist',
          style: TextStyle(color: _textPrimary, fontWeight: FontWeight.bold),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: TextStyle(color: _textPrimary),
          decoration: InputDecoration(
            labelText: 'Playlist Name',
            labelStyle: TextStyle(color: _textDark),
            filled: true,
            fillColor: _bgDark,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TextStyle(color: _textDark)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _primary,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (confirm == true && controller.text.trim().isNotEmpty) {
      final pl = await M3uPlaylistService.instance.createPlaylist(
        name: controller.text.trim(),
        tracks: songsToAdd,
      );
      await _loadM3uPlaylists();
      _toggleSelectionMode(false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Created playlist "${pl.name}" with ${songsToAdd.length} tracks'),
          ),
        );
      }
    }
  }

  Widget _buildSelectionActionBar(
    List<CachedStreamItem> displayedItems, {
    bool isDesktop = false,
  }) {
    final selectedCount = _selectedTrackPaths.length;
    final allSelected = selectedCount == displayedItems.length &&
        displayedItems.isNotEmpty;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 10 : 6,
        vertical: isDesktop ? 6 : 4,
      ),
      decoration: BoxDecoration(
        color: _primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(isDesktop ? 16 : 14),
        border: Border.all(
          color: _primary.withValues(alpha: 0.45),
          width: 1.2,
        ),
      ),
      child: Row(
        children: [
          // Close button to cancel selection mode
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            icon: Icon(Icons.close_rounded,
                size: isDesktop ? 22 : 19, color: _textPrimary),
            tooltip: 'Cancel selection',
            onPressed: () => _toggleSelectionMode(false),
          ),
          const SizedBox(width: 4),

          // Selection count badge
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: isDesktop ? 10 : 7,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: _primary.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              isDesktop ? '$selectedCount Selected' : '$selectedCount',
              style: TextStyle(
                color: _textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: isDesktop ? 13.5 : 12,
              ),
            ),
          ),
          const SizedBox(width: 6),

          // Actions inside M3ESegmentedButton - compact and never overstretches on mobile!
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isDesktop ? 340 : 255,
                        minWidth: isDesktop ? 280 : 210,
                      ),
                      child: M3ESegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: [
                          M3ESegment<String>(
                            value: 'selectAll',
                            semanticLabel:
                                allSelected ? 'Deselect all' : 'Select all',
                            icon: Tooltip(
                              message:
                                  allSelected ? 'Deselect all' : 'Select all',
                              child: Icon(
                                allSelected
                                    ? Icons.deselect_rounded
                                    : Icons.select_all_rounded,
                                size: isDesktop ? 20 : 17,
                              ),
                            ),
                          ),
                          M3ESegment<String>(
                            value: 'playlist',
                            semanticLabel: 'Add to playlist',
                            icon: Tooltip(
                              message: 'Add to playlist',
                              child: Icon(
                                Icons.playlist_add_rounded,
                                size: isDesktop ? 20 : 17,
                              ),
                            ),
                          ),
                          M3ESegment<String>(
                            value: 'queue',
                            semanticLabel: 'Add to queue',
                            icon: Tooltip(
                              message: 'Add to queue',
                              child: Icon(
                                Icons.queue_music_rounded,
                                size: isDesktop ? 20 : 17,
                              ),
                            ),
                          ),
                          M3ESegment<String>(
                            value: 'delete',
                            semanticLabel: 'Delete selected',
                            icon: Tooltip(
                              message: 'Delete selected',
                              child: Icon(
                                Icons.delete_outline_rounded,
                                size: isDesktop ? 20 : 17,
                                color: Colors.redAccent,
                              ),
                            ),
                          ),
                          M3ESegment<String>(
                            value: 'play',
                            semanticLabel: 'Play selected',
                            icon: Tooltip(
                              message: 'Play selected',
                              child: Icon(
                                Icons.play_arrow_rounded,
                                size: isDesktop ? 23 : 19,
                                color: _primary,
                              ),
                            ),
                          ),
                        ],
                        selected: const <String>{},
                        onSelectionChanged: (selectedSet) {
                          if (selectedSet.isEmpty) return;
                          final action = selectedSet.first;
                          switch (action) {
                            case 'selectAll':
                              if (allSelected) {
                                _deselectAllTracks();
                              } else {
                                _selectAllTracks(displayedItems);
                              }
                              break;
                            case 'playlist':
                              _showAddToPlaylistSheet(
                                  allTracks: displayedItems);
                              break;
                            case 'queue':
                              _queueSelectedTracks(displayedItems);
                              break;
                            case 'delete':
                              _deleteSelectedTracks(displayedItems);
                              break;
                            case 'play':
                              _playSelectedTracks(displayedItems);
                              break;
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                    // More options popup menu
                    PopupMenuButton<String>(
                      icon: Icon(Icons.more_vert_rounded,
                          size: isDesktop ? 20 : 18, color: _textPrimary),
                      tooltip: 'More actions',
                      color: _surfaceColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      onSelected: (val) {
                        switch (val) {
                          case 'shuffle':
                            _playSelectedTracks(displayedItems, shuffle: true);
                            break;
                          case 'share':
                            _shareSelectedTracks(displayedItems);
                            break;
                          case 'selectAll':
                            _selectAllTracks(displayedItems);
                            break;
                          case 'deselectAll':
                            _deselectAllTracks();
                            break;
                        }
                      },
                      itemBuilder: (ctx) => [
                        PopupMenuItem(
                          value: 'shuffle',
                          child: Row(
                            children: [
                              Icon(Icons.shuffle_rounded,
                                  color: _primary, size: 18),
                              const SizedBox(width: 10),
                              const Text('Shuffle Selected'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'share',
                          child: Row(
                            children: [
                              Icon(Icons.share_rounded,
                                  color: Colors.blueAccent, size: 18),
                              const SizedBox(width: 10),
                              const Text('Share Selected'),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          value: allSelected ? 'deselectAll' : 'selectAll',
                          child: Row(
                            children: [
                              Icon(
                                allSelected
                                    ? Icons.deselect_rounded
                                    : Icons.select_all_rounded,
                                color: _textPrimary,
                                size: 18,
                              ),
                              const SizedBox(width: 10),
                              Text(allSelected
                                  ? 'Deselect All'
                                  : 'Select All'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _playAndPop(List<CachedStreamItem> tracks, {int initialIndex = 0}) {
    widget.onPlayTracks(tracks, initialIndex: initialIndex);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  List<CachedStreamItem> _filterAndSort(List<CachedStreamItem> items) {
    var filtered = items.where((item) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return item.title.toLowerCase().contains(q) ||
          item.artist.toLowerCase().contains(q);
    }).toList();

    switch (_sortBy) {
      case 'Name (A-Z)':
        filtered.sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case 'Name (Z-A)':
        filtered.sort(
            (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()));
        break;
      case 'Size (Largest)':
        filtered.sort((a, b) => b.fileSizeBytes.compareTo(a.fileSizeBytes));
        break;
      case 'Size (Smallest)':
        filtered.sort((a, b) => a.fileSizeBytes.compareTo(b.fileSizeBytes));
        break;
      case 'Date Added':
      default:
        filtered.sort((a, b) => b.cachedAt.compareTo(a.cachedAt));
        break;
    }
    return filtered;
  }

  void _confirmClearAll(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Clear Stream Cache?',
          style: TextStyle(color: _textPrimary, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'This will delete all locally cached audio stream files. New streams will re-cache when played.',
          style: TextStyle(color: _textDark, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: TextStyle(color: _textDark)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              Navigator.of(ctx).pop();
              await CachedStreamService.instance.clearAllCache();
              if (mounted) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Stream cache cleared.')),
                );
              }
            },
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
  }

  void _handleSongOption(CachedStreamItem track, SongOption option) async {
    switch (option) {
      case SongOption.queue:
        if (widget.onQueueTrack != null) {
          final trackInfo = TrackInfo(
            videoId: track.filePath,
            title: track.title,
            artist: track.artist,
            thumbnailUrl: track.thumbnailUrl,
            durationSeconds: track.durationSeconds,
          );
          widget.onQueueTrack!(trackInfo);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Added "${track.title}" to queue'),
                duration: const Duration(seconds: 2),
              ),
            );
          }
        }
        break;
      case SongOption.addToPlaylist:
        _showAddToPlaylistSheet(
          explicitTracks: [track],
          allTracks: CachedStreamService.instance.cachedStreamsNotifier.value,
        );
        break;
      case SongOption.info:
        MusicInfoDialog.show(
          context,
          title: track.title,
          artist: track.artist,
          sourceType: 'online',
          videoId: track.filePath,
          codec: 'MP3 / Opus (Cached)',
          fileSizeBytes: track.fileSizeBytes,
          duration: Duration(seconds: track.durationSeconds),
        );
        break;
      case SongOption.share:
        if (File(track.filePath).existsSync()) {
          try {
            await Share.shareXFiles(
              [XFile(track.filePath)],
              text: '${track.title} - ${track.artist}',
            );
          } catch (e) {
            debugPrint('Error sharing file: $e');
          }
        }
        break;
      case SongOption.delete:
        await CachedStreamService.instance.removeCachedStream(track.filePath);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Removed "${track.title}" from cache'),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        break;
    }
  }

  void _showTrackOptions(
      BuildContext context, CachedStreamItem track, bool isDesktop) {
    showModalBottomSheet(
      context: context,
      backgroundColor: _surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header tile with artwork
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: Row(
                    children: [
                      _buildArtwork(track, 48, isDesktop),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${track.artist.isNotEmpty ? track.artist : "Online Stream"} • ${track.formattedSize}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: _textDark, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 24, thickness: 0.5),

                // Option: Queue Next
                if (widget.onQueueTrack != null)
                  ListTile(
                    leading:
                        Icon(Icons.queue_music_rounded, color: _textPrimary),
                    title: Text('Add to Queue',
                        style: TextStyle(color: _textPrimary)),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _handleSongOption(track, SongOption.queue);
                    },
                  ),

                // Option: Add to Playlist
                ListTile(
                  leading:
                      Icon(Icons.playlist_add_rounded, color: _primary),
                  title: Text('Add to Playlist',
                      style: TextStyle(color: _textPrimary)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _handleSongOption(track, SongOption.addToPlaylist);
                  },
                ),

                // Option: Select & Multi-select
                ListTile(
                  leading:
                      Icon(Icons.checklist_rounded, color: _textPrimary),
                  title: Text('Select Tracks',
                      style: TextStyle(color: _textPrimary)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _toggleSelectionMode(true);
                    _toggleTrackSelection(track.filePath);
                  },
                ),

                // Option: Song Details & Diagnostics
                ListTile(
                  leading: Icon(Icons.info_outline_rounded, color: _primary),
                  title: Text('Track Details & Cache Info',
                      style: TextStyle(color: _textPrimary)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _handleSongOption(track, SongOption.info);
                  },
                ),

                // Option: Share File
                if (File(track.filePath).existsSync())
                  ListTile(
                    leading:
                        Icon(Icons.share_outlined, color: Colors.blueAccent),
                    title: Text('Share Audio File',
                        style: TextStyle(color: _textPrimary)),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _handleSongOption(track, SongOption.share);
                    },
                  ),

                // Option: Remove from Cache
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded,
                      color: Colors.redAccent),
                  title: const Text('Delete from Cache',
                      style: TextStyle(color: Colors.redAccent)),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _handleSongOption(track, SongOption.delete);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 800;
        final contentMaxWidth = isDesktop ? 1000.0 : double.infinity;

        return Scaffold(
          backgroundColor: _bgDark,
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: contentMaxWidth),
                child: Column(
                  children: [
                    // Header Bar
                    _buildHeader(isDesktop),

                    // Search & Filter bar (if searching)
                    if (_isSearching) _buildSearchBar(isDesktop),

                    // Main Content
                    Expanded(
                      child: ValueListenableBuilder<List<CachedStreamItem>>(
                        valueListenable:
                            CachedStreamService.instance.cachedStreamsNotifier,
                        builder: (context, rawItems, _) {
                          if (rawItems.isEmpty) {
                            return _buildEmptyState(isDesktop);
                          }

                          final items = _filterAndSort(rawItems);

                          return Column(
                            children: [
                              _buildViewTabs(isDesktop, rawItems),
                              if (_activeTab == CachedStreamsTab.tracks &&
                                  _isSelectionMode)
                                Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: isDesktop ? 32 : 16,
                                    vertical: 4,
                                  ),
                                  child: _buildSelectionActionBar(items,
                                      isDesktop: isDesktop),
                                ),
                              Expanded(
                                child: _activeTab == CachedStreamsTab.tracks
                                    ? (items.isEmpty && _searchQuery.isNotEmpty
                                        ? Center(
                                            child: Text(
                                              'No cached streams matching "$_searchQuery"',
                                              style: TextStyle(
                                                  color: _textDark,
                                                  fontSize: 15),
                                            ),
                                          )
                                        : _buildListContent(
                                            items, rawItems, isDesktop))
                                    : _buildAlbumsContent(
                                        rawItems, isDesktop),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(bool isDesktop) {
    return Container(
      padding: EdgeInsets.fromLTRB(
        isDesktop ? 32 : 16,
        isDesktop ? 24 : 16,
        isDesktop ? 32 : 16,
        12,
      ),
      decoration: BoxDecoration(
        color: _bgDark,
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.05)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              IconButton(
                icon: Icon(Icons.keyboard_arrow_down,
                    color: _textPrimary, size: isDesktop ? 26 : 22),
                onPressed: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cached Streams',
                    style: TextStyle(
                      fontSize: isDesktop ? 28 : 22,
                      fontWeight: FontWeight.bold,
                      color: _textPrimary,
                      letterSpacing: -0.5,
                    ),
                  ),
                  ValueListenableBuilder<int>(
                    valueListenable:
                        CachedStreamService.instance.totalSizeBytesNotifier,
                    builder: (context, totalBytes, _) {
                      return ValueListenableBuilder<List<CachedStreamItem>>(
                        valueListenable:
                            CachedStreamService.instance.cachedStreamsNotifier,
                        builder: (context, items, _) {
                          return Text(
                            '${items.length} Tracks • ${CachedStreamService.formatBytes(totalBytes)} Cached',
                            style: TextStyle(
                              color: _textDark,
                              fontSize: isDesktop ? 13 : 11,
                              fontWeight: FontWeight.w500,
                            ),
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                icon: Icon(
                  _isSearching ? Icons.close_rounded : Icons.search_rounded,
                  color: _textPrimary,
                  size: isDesktop ? 24 : 22,
                ),
                tooltip: _isSearching ? 'Close Search' : 'Search Cached Streams',
                onPressed: () {
                  setState(() {
                    _isSearching = !_isSearching;
                    if (!_isSearching) {
                      _searchQuery = '';
                      _searchController.clear();
                    }
                  });
                },
              ),
              if (_activeTab == CachedStreamsTab.tracks)
                IconButton(
                  icon: Icon(
                    _isSelectionMode
                        ? Icons.check_circle_rounded
                        : Icons.checklist_rounded,
                    color: _isSelectionMode ? _primary : _textPrimary,
                    size: isDesktop ? 24 : 22,
                  ),
                  tooltip: _isSelectionMode
                      ? 'Cancel Selection'
                      : 'Select Tracks',
                  onPressed: () =>
                      _toggleSelectionMode(!_isSelectionMode),
                ),
              // View Mode Selector
              PopupMenuButton<TrackViewMode>(
                icon: Icon(_trackViewMode.icon,
                    color: _textPrimary, size: isDesktop ? 24 : 22),
                tooltip: 'View Mode',
                color: _surfaceColor,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                onSelected: (mode) {
                  setState(() => _trackViewMode = mode);
                },
                itemBuilder: (ctx) => TrackViewMode.values
                    .map((mode) => PopupMenuItem(
                          value: mode,
                          child: Row(
                            children: [
                              Icon(mode.icon,
                                  color: _trackViewMode == mode
                                      ? _primary
                                      : _textDark,
                                  size: 18),
                              const SizedBox(width: 10),
                              Text(mode.label,
                                  style: TextStyle(
                                    color: _trackViewMode == mode
                                        ? _primary
                                        : _textPrimary,
                                    fontWeight: _trackViewMode == mode
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  )),
                            ],
                          ),
                        ))
                    .toList(),
              ),
              PopupMenuButton<String>(
                icon: Icon(Icons.sort_rounded,
                    color: _textPrimary, size: isDesktop ? 24 : 22),
                tooltip: 'Sort Options',
                color: _surfaceColor,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                onSelected: (val) {
                  setState(() => _sortBy = val);
                },
                itemBuilder: (ctx) => [
                  'Date Added',
                  'Name (A-Z)',
                  'Name (Z-A)',
                  'Size (Largest)',
                  'Size (Smallest)',
                ]
                    .map((option) => PopupMenuItem(
                          value: option,
                          child: Row(
                            children: [
                              if (_sortBy == option)
                                Icon(Icons.check_rounded,
                                    color: _primary, size: 18)
                              else
                                const SizedBox(width: 18),
                              const SizedBox(width: 8),
                              Text(option,
                                  style: TextStyle(color: _textPrimary)),
                            ],
                          ),
                        ))
                    .toList(),
              ),
              IconButton(
                icon: const Icon(Icons.delete_sweep_rounded,
                    color: Colors.redAccent, size: 22),
                tooltip: 'Clear Stream Cache',
                onPressed: () => _confirmClearAll(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(bool isDesktop) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 32 : 16,
        vertical: 8,
      ),
      color: _bgDark,
      child: TextField(
        controller: _searchController,
        autofocus: true,
        style: TextStyle(color: _textPrimary, fontSize: 14),
        decoration: InputDecoration(
          hintText: _activeTab == CachedStreamsTab.tracks
              ? 'Search cached songs or artists...'
              : 'Search cached albums or artists...',
          hintStyle: TextStyle(color: _textDark.withValues(alpha: 0.7)),
          prefixIcon: Icon(Icons.search_rounded, color: _primary, size: 20),
          filled: true,
          fillColor: _surfaceColor,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
        onChanged: (val) {
          setState(() => _searchQuery = val.trim());
        },
      ),
    );
  }

  Widget _buildViewTabs(bool isDesktop, List<CachedStreamItem> rawItems) {
    final albums = _getCachedAlbums(rawItems);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 32 : 16,
        vertical: 6,
      ),
      child: Row(
        children: [
          _buildTabChip(
            label: 'Tracks (${rawItems.length})',
            icon: Icons.music_note_rounded,
            isSelected: _activeTab == CachedStreamsTab.tracks,
            onTap: () => setState(() => _activeTab = CachedStreamsTab.tracks),
          ),
          const SizedBox(width: 8),
          _buildTabChip(
            label: 'Albums (${albums.length})',
            icon: Icons.album_rounded,
            isSelected: _activeTab == CachedStreamsTab.albums,
            onTap: () {
              setState(() {
                _activeTab = CachedStreamsTab.albums;
                _toggleSelectionMode(false);
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTabChip({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: isSelected ? _primary.withValues(alpha: 0.16) : _surfaceColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected ? _primary : _outline.withValues(alpha: 0.15),
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected ? _primary : _textDark,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? _primary : _textDark,
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<CachedAlbum> _getCachedAlbums(List<CachedStreamItem> items) {
    final Map<String, List<CachedStreamItem>> groups = {};
    for (final item in items) {
      final key = (item.album != null && item.album!.trim().isNotEmpty)
          ? item.album!.trim()
          : (item.albumArtist != null && item.albumArtist!.trim().isNotEmpty
              ? '${item.albumArtist} - Singles'
              : 'Singles & Loose Streams');
      groups.putIfAbsent(key, () => []).add(item);
    }

    final albums = <CachedAlbum>[];
    for (final entry in groups.entries) {
      final albumTracks = List<CachedStreamItem>.from(entry.value);
      albumTracks.sort((a, b) {
        if (a.trackNumber != null && b.trackNumber != null) {
          return a.trackNumber!.compareTo(b.trackNumber!);
        }
        return a.title.compareTo(b.title);
      });

      final firstWithThumb = albumTracks.firstWhere(
        (t) => t.thumbnailUrl != null && t.thumbnailUrl!.isNotEmpty,
        orElse: () => albumTracks.first,
      );

      final totalSize =
          albumTracks.fold<int>(0, (sum, t) => sum + t.fileSizeBytes);
      final latestDate = albumTracks.map((t) => t.cachedAt).reduce(
            (a, b) => a.isAfter(b) ? a : b,
          );

      albums.add(CachedAlbum(
        title: entry.key,
        albumId: albumTracks.first.albumId,
        artist: albumTracks.first.albumArtist ?? albumTracks.first.artist,
        thumbnailUrl: firstWithThumb.thumbnailUrl,
        tracks: albumTracks,
        totalSizeBytes: totalSize,
        lastModified: latestDate,
      ));
    }

    return albums;
  }

  List<CachedAlbum> _filterAndSortAlbums(List<CachedAlbum> albums) {
    var filtered = albums.where((album) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return album.title.toLowerCase().contains(q) ||
          album.artist.toLowerCase().contains(q) ||
          album.tracks.any((t) => t.title.toLowerCase().contains(q));
    }).toList();

    switch (_sortBy) {
      case 'Name (A-Z)':
        filtered.sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        break;
      case 'Name (Z-A)':
        filtered.sort(
            (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()));
        break;
      case 'Size (Largest)':
        filtered.sort((a, b) => b.totalSizeBytes.compareTo(a.totalSizeBytes));
        break;
      case 'Size (Smallest)':
        filtered.sort((a, b) => a.totalSizeBytes.compareTo(b.totalSizeBytes));
        break;
      case 'Date Added':
      default:
        filtered.sort((a, b) => b.lastModified.compareTo(a.lastModified));
        break;
    }
    return filtered;
  }

  Widget _buildAlbumsContent(
      List<CachedStreamItem> rawItems, bool isDesktop) {
    final allAlbums = _getCachedAlbums(rawItems);
    final albums = _filterAndSortAlbums(allAlbums);

    if (albums.isEmpty) {
      if (_searchQuery.isNotEmpty) {
        return Center(
          child: Text(
            'No cached albums matching "$_searchQuery"',
            style: TextStyle(color: _textDark, fontSize: 15),
          ),
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.album_rounded,
                  size: 64, color: _textDark.withValues(alpha: 0.3)),
              const SizedBox(height: 16),
              Text(
                'No Cached Albums',
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Download an album using "Download All" on any album screen to access it offline here.',
                textAlign: TextAlign.center,
                style: TextStyle(color: _textDark, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 32 : 16,
        vertical: 8,
      ).copyWith(bottom: 140),
      itemCount: 1 + albums.length,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _buildAlbumSummaryCard(albums, isDesktop);
        }
        final albumIdx = index - 1;
        final album = albums[albumIdx];
        final isFirst = albumIdx == 0;
        final isLast = albumIdx == albums.length - 1;

        return _buildAlbumCard(
          album,
          isDesktop: isDesktop,
          isFirst: isFirst,
          isLast: isLast,
        );
      },
    );
  }

  Widget _buildAlbumSummaryCard(List<CachedAlbum> albums, bool isDesktop) {
    final totalTracks =
        albums.fold<int>(0, (sum, a) => sum + a.tracks.length);

    return Padding(
      padding: const EdgeInsets.only(top: 4.0, bottom: 12.0),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: _primary,
                foregroundColor: Colors.black,
                padding: EdgeInsets.symmetric(vertical: isDesktop ? 16 : 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 22),
              label: Text(
                'Play Random Album',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              onPressed: () {
                if (albums.isEmpty) return;
                final randAlbum = (List<CachedAlbum>.from(albums)..shuffle()).first;
                _playAndPop(randAlbum.tracks, initialIndex: 0);
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: _outline.withValues(alpha: 0.3)),
                padding: EdgeInsets.symmetric(vertical: isDesktop ? 16 : 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: Icon(Icons.album_rounded, color: _textPrimary, size: 18),
              label: Text(
                '${albums.length} Albums • $totalTracks Tracks',
                style: TextStyle(
                  color: _textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlbumCard(
    CachedAlbum album, {
    required bool isDesktop,
    bool isFirst = false,
    bool isLast = false,
  }) {
    final borderRadius = BorderRadius.only(
      topLeft: Radius.circular(isFirst ? 20 : 6),
      topRight: Radius.circular(isFirst ? 20 : 6),
      bottomLeft: Radius.circular(isLast ? 20 : 6),
      bottomRight: Radius.circular(isLast ? 20 : 6),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 3.0),
      child: Material(
        color: _surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(color: _outline.withValues(alpha: 0.12)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _showAlbumDetailSheet(album, isDesktop),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                _buildAlbumArt(album, isDesktop ? 56 : 48, isDesktop),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        album.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: isDesktop ? 16 : 14.5,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${album.artist} • ${album.tracks.length} ${album.tracks.length == 1 ? "Track" : "Tracks"} • ${CachedStreamService.formatBytes(album.totalSizeBytes)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _textDark,
                          fontSize: isDesktop ? 13 : 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: Icon(Icons.play_circle_fill_rounded,
                      color: _primary, size: isDesktop ? 34 : 30),
                  tooltip: 'Play Album',
                  onPressed: () => _playAndPop(album.tracks, initialIndex: 0),
                ),
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert_rounded,
                      color: _textDark, size: isDesktop ? 22 : 20),
                  color: _surfaceColor,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  onSelected: (val) {
                    if (val == 'play') {
                      _playAndPop(album.tracks, initialIndex: 0);
                    } else if (val == 'shuffle') {
                      final shuffled = List<CachedStreamItem>.from(album.tracks)..shuffle();
                      _playAndPop(shuffled, initialIndex: 0);
                    } else if (val == 'view') {
                      _showAlbumDetailSheet(album, isDesktop);
                    } else if (val == 'delete') {
                      _confirmDeleteAlbum(album);
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: 'play',
                      child: Row(
                        children: [
                          Icon(Icons.play_arrow_rounded, color: _primary, size: 20),
                          const SizedBox(width: 10),
                          const Text('Play Album'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'shuffle',
                      child: Row(
                        children: [
                          Icon(Icons.shuffle_rounded, color: _textPrimary, size: 20),
                          const SizedBox(width: 10),
                          const Text('Shuffle Album'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'view',
                      child: Row(
                        children: [
                          Icon(Icons.list_rounded, color: _textPrimary, size: 20),
                          const SizedBox(width: 10),
                          const Text('View Tracks'),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: const [
                          Icon(Icons.delete_sweep_rounded, color: Colors.redAccent, size: 20),
                          SizedBox(width: 10),
                          Text('Delete Album', style: TextStyle(color: Colors.redAccent)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAlbumArt(CachedAlbum album, double size, bool isDesktop) {
    for (final track in album.tracks) {
      if (track.artworkFile.existsSync()) {
        return _buildArtwork(track, size, isDesktop);
      }
    }
    if (album.thumbnailUrl != null && album.thumbnailUrl!.isNotEmpty) {
      return SizedBox(
        width: size,
        height: size,
        child: M3EContainer(
          Shapes.pill,
          color: _bgDark,
          clipBehavior: Clip.antiAlias,
          child: CachedNetworkImage(
            imageUrl: album.thumbnailUrl!,
            fit: BoxFit.cover,
            memCacheWidth: 160,
            memCacheHeight: 160,
            errorWidget: (_, __, ___) => _buildAlbumFallbackArt(album, size),
          ),
        ),
      );
    }
    return _buildAlbumFallbackArt(album, size);
  }

  Widget _buildAlbumFallbackArt(CachedAlbum album, double size) {
    final firstPath = album.tracks.isNotEmpty ? album.tracks.first.filePath : null;
    if (firstPath != null && File(firstPath).existsSync()) {
      return LocalAlbumArt(
        path: firstPath,
        size: size,
        shape: Shapes.pill,
        useM3Shape: true,
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: _surfaceColor,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Center(
        child: Icon(
          Icons.album_rounded,
          color: _textDark.withValues(alpha: 0.5),
          size: size * 0.55,
        ),
      ),
    );
  }

  void _showAlbumDetailSheet(CachedAlbum album, bool isDesktop) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.75,
          maxChildSize: 0.95,
          minChildSize: 0.45,
          expand: false,
          builder: (dCtx, scrollController) {
            return SafeArea(
              child: Column(
                children: [
                  Center(
                    child: Container(
                      margin: const EdgeInsets.only(top: 10, bottom: 12),
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: _textDark.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20.0),
                    child: Row(
                      children: [
                        _buildAlbumArt(album, isDesktop ? 72 : 64, isDesktop),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                album.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _textPrimary,
                                  fontSize: isDesktop ? 20 : 17,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${album.artist} • ${album.tracks.length} Tracks',
                                style: TextStyle(
                                  color: _textDark,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                CachedStreamService.formatBytes(album.totalSizeBytes),
                                style: TextStyle(
                                  color: _primary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20.0),
                    child: Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: _primary,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.play_arrow_rounded, size: 22),
                            label: const Text(
                              'Play Album',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _playAndPop(album.tracks, initialIndex: 0);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.shuffle_rounded, size: 18),
                          label: const Text('Shuffle'),
                          onPressed: () {
                            Navigator.pop(ctx);
                            final shuffled = List<CachedStreamItem>.from(album.tracks)..shuffle();
                            _playAndPop(shuffled, initialIndex: 0);
                          },
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded,
                              color: Colors.redAccent),
                          tooltip: 'Delete Album',
                          onPressed: () {
                            Navigator.pop(ctx);
                            _confirmDeleteAlbum(album);
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1, thickness: 0.5),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      itemCount: album.tracks.length,
                      itemBuilder: (tCtx, tIndex) {
                        final t = album.tracks[tIndex];
                        return ListTile(
                          leading: SizedBox(
                            width: 28,
                            child: Text(
                              '${t.trackNumber ?? (tIndex + 1)}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: _textDark,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          title: Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _textPrimary,
                              fontWeight: FontWeight.w500,
                              fontSize: 14.5,
                            ),
                          ),
                          subtitle: Text(
                            '${t.formattedDuration} • ${t.formattedSize}',
                            style: TextStyle(color: _textDark, fontSize: 12),
                          ),
                          trailing: IconButton(
                            icon: Icon(Icons.play_circle_outline_rounded,
                                color: _primary),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _playAndPop(album.tracks, initialIndex: tIndex);
                            },
                          ),
                          onTap: () {
                            Navigator.pop(ctx);
                            _playAndPop(album.tracks, initialIndex: tIndex);
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _confirmDeleteAlbum(CachedAlbum album) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Delete "${album.title}"?',
          style: TextStyle(color: _textPrimary, fontWeight: FontWeight.bold),
        ),
        content: Text(
          'This will remove all ${album.tracks.length} tracks of this album (${CachedStreamService.formatBytes(album.totalSizeBytes)}) from your offline cache.',
          style: TextStyle(color: _textDark, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancel', style: TextStyle(color: _textDark)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await CachedStreamService.instance
                  .removeAlbumFromCache(album.title, albumId: album.albumId);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Deleted "${album.title}" from cache.'),
                  ),
                );
              }
            },
            child: const Text('Delete All'),
          ),
        ],
      ),
    );
  }

  Widget _buildActionSummaryCard(List<CachedStreamItem> allItems,
      List<CachedStreamItem> displayedItems, bool isDesktop) {
    return Padding(
      padding: const EdgeInsets.only(top: 4.0, bottom: 12.0),
      child: Row(
        children: [
          // Play All Button
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: _primary,
                foregroundColor: Colors.black,
                padding: EdgeInsets.symmetric(vertical: isDesktop ? 16 : 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 22),
              label: Text(
                'Play All (${displayedItems.length})',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              onPressed: () {
                _playAndPop(displayedItems, initialIndex: 0);
              },
            ),
          ),
          const SizedBox(width: 8),
          // Shuffle Button
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: _textPrimary,
                side: BorderSide(
                    color: _outline.withValues(alpha: 0.25), width: 1),
                padding: EdgeInsets.symmetric(vertical: isDesktop ? 16 : 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.shuffle_rounded, size: 20),
              label: const Text(
                'Shuffle',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
              ),
              onPressed: () {
                final shuffled = List<CachedStreamItem>.from(displayedItems)
                  ..shuffle();
                _playAndPop(shuffled, initialIndex: 0);
              },
            ),
          ),
          const SizedBox(width: 8),
          // Select Button
          IconButton.filledTonal(
            style: IconButton.styleFrom(
              backgroundColor: _surfaceColor,
              foregroundColor: _textPrimary,
              padding: EdgeInsets.all(isDesktop ? 14 : 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                    color: _outline.withValues(alpha: 0.25), width: 1),
              ),
            ),
            icon: Icon(Icons.checklist_rounded, size: isDesktop ? 22 : 20),
            tooltip: 'Select Tracks',
            onPressed: () {
              _toggleSelectionMode(true);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildListContent(List<CachedStreamItem> items,
      List<CachedStreamItem> rawItems, bool isDesktop) {
    if (_trackViewMode == TrackViewMode.compact) {
      final showSummaryCard = !_isSelectionMode;
      final itemCount = showSummaryCard ? 1 + items.length : items.length;
      return ListView.builder(
        padding: EdgeInsets.symmetric(
          horizontal: isDesktop ? 32 : 16,
          vertical: 8,
        ).copyWith(bottom: 140),
        itemCount: itemCount,
        itemBuilder: (context, index) {
          if (showSummaryCard && index == 0) {
            return _buildActionSummaryCard(rawItems, items, isDesktop);
          }
          final itemIndex = showSummaryCard ? index - 1 : index;
          final track = items[itemIndex];
          final isFirst = itemIndex == 0;
          final isLast = itemIndex == items.length - 1;

          return _buildCompactTrackItem(
            track,
            items,
            itemIndex,
            isDesktop: isDesktop,
            isFirst: isFirst,
            isLast: isLast,
            isSelectionMode: _isSelectionMode,
            isSelected: _selectedTrackPaths.contains(track.filePath),
            onSelectionChanged: (_) => _toggleTrackSelection(track.filePath),
          );
        },
      );
    } else if (_trackViewMode == TrackViewMode.grid) {
      return CustomScrollView(
        slivers: [
          if (!_isSelectionMode)
            SliverPadding(
              padding: EdgeInsets.symmetric(
                horizontal: isDesktop ? 32 : 16,
                vertical: 8,
              ),
              sliver: SliverToBoxAdapter(
                child: _buildActionSummaryCard(rawItems, items, isDesktop),
              ),
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              isDesktop ? 32 : 16,
              _isSelectionMode ? 8 : 0,
              isDesktop ? 32 : 16,
              140,
            ),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: isDesktop ? 4 : 2,
                childAspectRatio: 0.78,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final track = items[index];
                  return _buildGridTrackItem(
                    track,
                    items,
                    index,
                    isDesktop: isDesktop,
                    isSelectionMode: _isSelectionMode,
                    isSelected: _selectedTrackPaths.contains(track.filePath),
                    onSelectionChanged: (_) =>
                        _toggleTrackSelection(track.filePath),
                  );
                },
                childCount: items.length,
              ),
            ),
          ),
        ],
      );
    } else {
      // Standard Virtualized ListView with connected M3E rounded card style matching library tracks screen
      final showSummaryCard = !_isSelectionMode;
      final itemCount = showSummaryCard ? 1 + items.length : items.length;
      return ListView.builder(
        padding: EdgeInsets.symmetric(
          horizontal: isDesktop ? 32 : 16,
          vertical: 8,
        ).copyWith(bottom: 140),
        itemCount: itemCount,
        itemBuilder: (context, index) {
          if (showSummaryCard && index == 0) {
            return _buildActionSummaryCard(rawItems, items, isDesktop);
          }
          final itemIndex = showSummaryCard ? index - 1 : index;
          final track = items[itemIndex];
          final isFirst = itemIndex == 0;
          final isLast = itemIndex == items.length - 1;

          return _buildStandardTrackItem(
            track,
            items,
            itemIndex,
            isDesktop: isDesktop,
            isFirst: isFirst,
            isLast: isLast,
            isSelectionMode: _isSelectionMode,
            isSelected: _selectedTrackPaths.contains(track.filePath),
            onSelectionChanged: (_) => _toggleTrackSelection(track.filePath),
          );
        },
      );
    }
  }

  /// Standard connected M3E card style
  Widget _buildStandardTrackItem(
    CachedStreamItem track,
    List<CachedStreamItem> allTracks,
    int index, {
    bool isDesktop = false,
    bool isFirst = false,
    bool isLast = false,
    bool isSelectionMode = false,
    bool isSelected = false,
    ValueChanged<bool?>? onSelectionChanged,
  }) {
    final borderRadius = BorderRadius.only(
      topLeft: Radius.circular(isFirst ? 20 : 6),
      topRight: Radius.circular(isFirst ? 20 : 6),
      bottomLeft: Radius.circular(isLast ? 20 : 6),
      bottomRight: Radius.circular(isLast ? 20 : 6),
    );
    final thumbSize = isDesktop ? 60.0 : 48.0;

    final itemColor =
        isSelected ? _primary.withValues(alpha: 0.16) : _surfaceColor;
    final borderColor = isSelected
        ? _primary.withValues(alpha: 0.55)
        : _outline.withValues(alpha: 0.12);

    return Padding(
      padding: const EdgeInsets.only(bottom: 3.0),
      child: Material(
        color: itemColor,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(
            color: borderColor,
            width: isSelected ? 1.4 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if (isSelectionMode) {
              _toggleTrackSelection(track.filePath);
            } else {
              _playAndPop(allTracks, initialIndex: index);
            }
          },
          onLongPress: () {
            if (!isSelectionMode) {
              _toggleSelectionMode(true);
            }
            _toggleTrackSelection(track.filePath);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                if (isSelectionMode) ...[
                  Checkbox(
                    value: isSelected,
                    activeColor: _primary,
                    checkColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                    side: BorderSide(
                      color: isSelected
                          ? _primary
                          : _textDark.withValues(alpha: 0.6),
                      width: 1.5,
                    ),
                    onChanged: onSelectionChanged,
                  ),
                  const SizedBox(width: 4),
                ],
                _buildArtwork(track, thumbSize, isDesktop, shape: Shapes.pill),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isDesktop ? 15 : 13.5,
                          fontWeight: FontWeight.w600,
                          color: _textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${track.artist.isNotEmpty ? track.artist : "Online Stream"} • ${track.durationSeconds > 0 ? "${track.formattedDuration} • " : ""}${track.formattedSize}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isDesktop ? 13 : 11.5,
                          color: _textDark,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (!isSelectionMode)
                  SongOptionsMenuButton(
                    iconSize: isDesktop ? 22 : 18,
                    onOptionSelected: (option) =>
                        _handleSongOption(track, option),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Compact connected M3E card style
  Widget _buildCompactTrackItem(
    CachedStreamItem track,
    List<CachedStreamItem> allTracks,
    int index, {
    bool isDesktop = false,
    bool isFirst = false,
    bool isLast = false,
    bool isSelectionMode = false,
    bool isSelected = false,
    ValueChanged<bool?>? onSelectionChanged,
  }) {
    final borderRadius = BorderRadius.only(
      topLeft: Radius.circular(isFirst ? 20 : 6),
      topRight: Radius.circular(isFirst ? 20 : 6),
      bottomLeft: Radius.circular(isLast ? 20 : 6),
      bottomRight: Radius.circular(isLast ? 20 : 6),
    );

    final itemColor =
        isSelected ? _primary.withValues(alpha: 0.16) : _surfaceColor;
    final borderColor = isSelected
        ? _primary.withValues(alpha: 0.55)
        : _outline.withValues(alpha: 0.12);

    return Padding(
      padding: const EdgeInsets.only(bottom: 3.0),
      child: Material(
        color: itemColor,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(
            color: borderColor,
            width: isSelected ? 1.4 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if (isSelectionMode) {
              _toggleTrackSelection(track.filePath);
            } else {
              _playAndPop(allTracks, initialIndex: index);
            }
          },
          onLongPress: () {
            if (!isSelectionMode) {
              _toggleSelectionMode(true);
            }
            _toggleTrackSelection(track.filePath);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                if (isSelectionMode) ...[
                  Checkbox(
                    value: isSelected,
                    activeColor: _primary,
                    checkColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                    side: BorderSide(
                      color: isSelected
                          ? _primary
                          : _textDark.withValues(alpha: 0.6),
                      width: 1.5,
                    ),
                    onChanged: onSelectionChanged,
                  ),
                  const SizedBox(width: 4),
                ],
                _buildArtwork(track, isDesktop ? 40 : 34, isDesktop,
                    shape: Shapes.pill),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isDesktop ? 14 : 12.5,
                          fontWeight: FontWeight.w600,
                          color: _textPrimary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        '${track.artist.isNotEmpty ? track.artist : "Online Stream"} • ${track.formattedSize}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isDesktop ? 12 : 11,
                          color: _textDark,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isSelectionMode)
                  SongOptionsMenuButton(
                    iconSize: isDesktop ? 18 : 16,
                    onOptionSelected: (option) =>
                        _handleSongOption(track, option),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// M3E Grid Card with Bento styling
  Widget _buildGridTrackItem(
    CachedStreamItem track,
    List<CachedStreamItem> allTracks,
    int index, {
    bool isDesktop = false,
    bool isSelectionMode = false,
    bool isSelected = false,
    ValueChanged<bool?>? onSelectionChanged,
  }) {
    const Shapes itemShape = Shapes.slanted;

    final itemBg = isSelected
        ? _primary.withValues(alpha: 0.16)
        : _surfaceColor.withAlpha(240);
    final itemBorder = isSelected
        ? _primary.withValues(alpha: 0.7)
        : _primary.withValues(alpha: 0.18);

    return RepaintBoundary(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            if (isSelectionMode) {
              _toggleTrackSelection(track.filePath);
            } else {
              _playAndPop(allTracks, initialIndex: index);
            }
          },
          onLongPress: () {
            if (!isSelectionMode) {
              _toggleSelectionMode(true);
            }
            _toggleTrackSelection(track.filePath);
          },
          child: M3EContainer(
            Shapes.bun,
            width: double.infinity,
            height: double.infinity,
            color: itemBg,
            border: BorderSide(
              color: itemBorder,
              width: isSelected ? 1.8 : 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
            padding: const EdgeInsets.all(10),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: _buildArtwork(
                          track,
                          double.infinity,
                          isDesktop,
                          shape: itemShape,
                        ),
                      ),
                      // Top-Left Checkbox in Selection Mode
                      if (isSelectionMode)
                        Positioned(
                          top: 4,
                          left: 4,
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: isSelected ? _primary : Colors.black54,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                            ),
                            child: isSelected
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ),
                      // Top-Right Options Badge (when not in selection mode)
                      if (!isSelectionMode)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: M3EContainer.circle(
                            width: 32,
                            height: 32,
                            color: Colors.black.withValues(alpha: 0.65),
                            child: SongOptionsMenuButton(
                              iconSize: 18,
                              onOptionSelected: (option) =>
                                  _handleSongOption(track, option),
                            ),
                          ),
                        ),
                      // Bottom-Right Play Badge (when not in selection mode)
                      if (!isSelectionMode)
                        Positioned(
                          bottom: 4,
                          right: 4,
                          child: M3EContainer.circle(
                            width: 32,
                            height: 32,
                            gradient: LinearGradient(
                              colors: [
                                _primary,
                                _primary.withValues(alpha: 0.8),
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.4),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              ),
                            ],
                            child: const Center(
                              child: Icon(
                                Icons.play_arrow_rounded,
                                size: 20,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: isDesktop ? 14 : 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        track.artist.isNotEmpty ? track.artist : "Online Stream",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _textDark,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    M3EShape(
                      itemShape,
                      width: 12,
                      height: 12,
                      color: _primary.withValues(alpha: 0.8),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildArtwork(
    CachedStreamItem track,
    double size,
    bool isDesktop, {
    Shapes shape = Shapes.pill,
  }) {
    final localCover = track.artworkFile;
    final hasLocal = localCover.existsSync();
    if (hasLocal || (track.thumbnailUrl?.isNotEmpty ?? false)) {
      return SizedBox(
        width: size == double.infinity ? null : size,
        height: size == double.infinity ? null : size,
        child: M3EContainer(
          shape,
          color: _bgDark,
          clipBehavior: Clip.antiAlias,
          child: hasLocal
              ? Image.file(
                  localCover,
                  fit: BoxFit.cover,
                  cacheWidth: 160,
                  errorBuilder: (_, __, ___) =>
                      _buildFallbackArtwork(track, size, shape),
                )
              : CachedNetworkImage(
                  imageUrl: track.thumbnailUrl!,
                  fit: BoxFit.cover,
                  memCacheWidth: 160,
                  memCacheHeight: 160,
                  errorWidget: (_, __, ___) =>
                      _buildFallbackArtwork(track, size, shape),
                ),
        ),
      );
    }
    return _buildFallbackArtwork(track, size, shape);
  }

  Widget _buildFallbackArtwork(
      CachedStreamItem track, double size, Shapes shape) {
    if (File(track.filePath).existsSync()) {
      return LocalAlbumArt(
        path: track.filePath,
        size: size == double.infinity ? 100 : size,
        shape: shape,
        useM3Shape: true,
      );
    }
    final isSquareOrInf = size == double.infinity;
    return SizedBox(
      width: isSquareOrInf ? null : size,
      height: isSquareOrInf ? null : size,
      child: M3EContainer(
        shape,
        gradient: LinearGradient(
          colors: [
            _primary.withValues(alpha: 0.8),
            const Color(0xFF004D40),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        child: Center(
          child: Icon(
            Icons.podcasts_rounded,
            color: Colors.white,
            size: isSquareOrInf ? 32 : (size * 0.45),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(bool isDesktop) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFF00796B), Color(0xFF004D40)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF00796B).withValues(alpha: 0.3),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: const Icon(
                Icons.cloud_download_rounded,
                color: Colors.white,
                size: 40,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'No Cached Streams Yet',
              style: TextStyle(
                color: _textPrimary,
                fontSize: isDesktop ? 22 : 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Text(
                'Tracks streamed from online sources are automatically saved here for quick offline replay. If the OS cleans up temp files, new streams are dynamically added.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _textDark,
                  fontSize: isDesktop ? 14 : 13,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
