import 'package:flutter/material.dart';

/// Closes the sheet it is in when the user pulls it down, the way Back does:
/// a form with unsaved input still asks first, and one that is saving stays.
/// (The sheet's own drag, enableDrag, would close without asking.)
///
/// A pull that scrolls the content doesn't count: the list must already be
/// at its top.
class PullDownToClose extends StatefulWidget {
  final Widget child;

  /// When set, only a pull that starts this close to the top counts, for a
  /// sheet whose lists use the same pull to refresh.
  final double? within;

  const PullDownToClose({super.key, required this.child, this.within});

  /// How far the finger must go down.
  static const double distance = 90;

  @override
  State<PullDownToClose> createState() => _PullDownToCloseState();
}

class _PullDownToCloseState extends State<PullDownToClose> {
  int? _pointer;
  Offset _start = Offset.zero;

  /// The content scrolled during this pull, so it isn't a pull on the sheet.
  bool _scrolled = false;

  void _onDown(PointerDownEvent e) {
    // A second finger (zoom) cancels the pull.
    if (_pointer != null) {
      _pointer = null;
      return;
    }
    if (widget.within != null && e.localPosition.dy > widget.within!) return;
    _pointer = e.pointer;
    _start = e.position;
    _scrolled = false;
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _pointer || _scrolled) return;
    final moved = e.position - _start;
    if (moved.dy < PullDownToClose.distance || moved.dx.abs() > moved.dy / 2) return;
    _pointer = null; // Once per pull.
    FocusScope.of(context).unfocus();
    Navigator.maybePop(context);
  }

  void _onEnd(PointerEvent e) {
    if (e.pointer == _pointer) _pointer = null;
  }

  bool _onScroll(ScrollUpdateNotification n) {
    // Bouncing past the top is still a pull on the sheet.
    if (n.metrics.axis == Axis.vertical && n.metrics.pixels > n.metrics.minScrollExtent) _scrolled = true;
    return false;
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: _onDown,
        onPointerMove: _onMove,
        onPointerUp: _onEnd,
        onPointerCancel: _onEnd,
        child: NotificationListener<ScrollUpdateNotification>(onNotification: _onScroll, child: widget.child),
      );
}
