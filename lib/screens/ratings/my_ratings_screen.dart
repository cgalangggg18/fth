import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../localization/app_phrases.dart';
import '../../services/ratings_service.dart';
import 'rate_orders_screen.dart';

/// Profile > Ratings: my average, Orders I can still rate, Ratings of me
/// (with "Ask for a review") and Ratings I gave (comments Staff did not show
/// can be rewritten). Capstone tickets 37 and 39.
class MyRatingsScreen extends StatefulWidget {
  const MyRatingsScreen({super.key});

  @override
  State<MyRatingsScreen> createState() => _MyRatingsScreenState();
}

class _MyRatingsScreenState extends State<MyRatingsScreen> {
  bool _loading = true;
  String? _error;
  MyRatingSummary _summary = const MyRatingSummary();
  List<OrderToRate> _toGive = const [];

  /// Orders with someone still to answer count as "to rate"; the others
  /// stay on the server's list only because a saved rating is hidden and
  /// can still be changed.
  String _toRateLabel(BuildContext context) {
    final waiting = _toGive.where((o) => o.waiting.isNotEmpty).length;
    if (waiting == 0) {
      return _toGive.length == 1
          ? context.tr('1 rating you can still change')
          : context.trf('{count} ratings you can still change', {'count': _toGive.length});
    }
    return waiting == 1 ? context.tr('1 Order to rate') : context.trf('{count} Orders to rate', {'count': waiting});
  }
  List<ReceivedRating> _received = const [];
  List<MyRating> _given = const [];

  Color get _accent => ratingAccent();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final (summary, toGive, received, given) =
        await (RatingsService.summary(), RatingsService.toGive(), RatingsService.received(), RatingsService.given()).wait;
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (!summary.success && !received.success) _error = summary.message;
      _summary = summary.data ?? const MyRatingSummary();
      _toGive = toGive.data ?? const [];
      _received = received.data ?? const [];
      _given = given.data ?? const [];
    });
  }

  String _date(DateTime? d) => d == null ? '' : DateFormat('MMM d, y').format(d);

  void _say(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: TrText(text)));

  Future<String?> _ask({required String title, required String hint, String initial = '', bool allowEmpty = false}) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: TrText(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 500,
          maxLines: 4,
          minLines: 2,
          decoration: InputDecoration(hintText: context.tr(hint), border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const TrText('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _accent),
            onPressed: () {
              final text = controller.text.trim();
              if (text.isEmpty && !allowEmpty) return;
              Navigator.pop(ctx, text);
            },
            child: const TrText('Send'),
          ),
        ],
      ),
    );
  }

  Future<void> _askReview(ReceivedRating r) async {
    final reason = await _ask(title: 'Ask for a review', hint: 'Why do you think this Rating is unfair?');
    if (reason == null || !mounted) return;
    final result = await RatingsService.askReview(r.id, reason);
    if (!mounted) return;
    _say(result.success ? 'Sent. Staff will look at this Rating again.' : result.message);
    if (result.success) _load();
  }

  Future<void> _rewrite(MyRating r) async {
    final text = await _ask(
      title: 'Rewrite your comment',
      hint: 'Your comment (leave empty to remove it)',
      initial: r.comment ?? '',
      allowEmpty: true,
    );
    if (text == null || !mounted) return;
    final result = await RatingsService.rewriteComment(r.id, text);
    if (!mounted) return;
    _say(result.success ? 'Saved. Your comment waits for Staff again.' : result.message);
    if (result.success) _load();
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accent;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios, color: Colors.grey, size: 20),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => Navigator.maybePop(context),
          ),
          titleSpacing: 0,
          title: TrText('Ratings', style: TextStyle(color: accent, fontWeight: FontWeight.bold)),
          bottom: TabBar(
            labelColor: accent,
            indicatorColor: accent,
            unselectedLabelColor: AppColors.textMuted,
            tabs: [
              Tab(text: context.tr('About me')),
              Tab(text: context.tr('I gave')),
            ],
          ),
        ),
        body: _loading
            ? Center(child: CircularProgressIndicator(color: accent))
            : _error != null
                ? _errorView(accent)
                : Column(
                    children: [
                      _header(accent),
                      Expanded(
                        child: TabBarView(
                          children: [
                            RefreshIndicator(onRefresh: _load, color: accent, child: _receivedList()),
                            RefreshIndicator(onRefresh: _load, color: accent, child: _givenList()),
                          ],
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }

  Widget _errorView(Color accent) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TrText(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const TrText('Try again')),
            ],
          ),
        ),
      );

  Widget _header(Color accent) {
    final avg = _summary.average;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.star_rounded, color: avg == null ? Colors.grey : Colors.amber.shade700, size: 30),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  avg == null
                      ? context.trf('{count} of {needed} ratings: your average shows from {needed}', {
                          'count': _summary.count,
                          'needed': _summary.shownFrom,
                        })
                      : context.trf('{average} ★ from {count} ratings', {
                          'average': avg.toStringAsFixed(1),
                          'count': _summary.count,
                        }),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          if (_toGive.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  await openRateOrders(context, _toGive);
                  if (mounted) _load();
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent,
                  side: BorderSide(color: accent),
                  minimumSize: const Size(0, 48),
                ),
                icon: const Icon(Icons.rate_review_outlined),
                label: Text(_toRateLabel(context)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stars(int? stars, {double size = 20}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            Icon(i <= (stars ?? 0) ? Icons.star_rounded : Icons.star_border_rounded, color: Colors.amber.shade700, size: size),
        ],
      );

  Widget _empty(String text) => ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(32),
            child: TrText(text, textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted)),
          ),
        ],
      );

  Widget _card({required List<Widget> children}) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey.shade300),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget _receivedList() {
    if (_received.isEmpty) return _empty('No ratings of you are shown yet. A Rating shows once you both rate, or 7 days after the Order.');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final r in _received)
          _card(children: [
            Row(
              children: [
                if (r.noOpinion)
                  TrText('No opinion', style: TextStyle(color: AppColors.textMuted))
                else if (r.starsRemoved)
                  TrText('Stars removed after a Rating Review', style: TextStyle(color: AppColors.textMuted))
                else
                  _stars(r.stars),
                const Spacer(),
                Text(
                  r.orderId == null ? '' : context.trf('Order #{order}', {'order': r.orderId}),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              context.trf('From {who} · {day}', {'who': context.tr(r.from), 'day': _date(r.revealedAt)}),
              style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            ),
            if (r.comment != null) ...[
              const SizedBox(height: 6),
              Text('"${r.comment}"'),
            ],
            if (r.reviewState != null) ...[
              const SizedBox(height: 6),
              Text(
                r.reviewState == 'asked'
                    ? context.tr('Review asked: waiting for Staff')
                    : '${context.tr(r.reviewStateText ?? 'Reviewed')}${r.reviewNote == null ? '' : ': ${r.reviewNote}'}',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textMuted),
              ),
            ],
            if (r.canAskReview)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _askReview(r),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  child: TrText('Ask for a review', style: TextStyle(color: _accent)),
                ),
              ),
          ]),
      ],
    );
  }

  String _commentState(MyRating r) => switch (r.commentState) {
        'pending' => 'Waiting for Staff',
        'approved' => 'Shown',
        'rejected' => 'Not shown',
        'removed' => 'Removed after a Rating Review',
        _ => '',
      };

  Widget _givenList() {
    if (_given.isEmpty) return _empty('You have not rated anyone yet.');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final r in _given)
          _card(children: [
            Row(
              children: [
                if (r.noOpinion) TrText('No opinion', style: TextStyle(color: AppColors.textMuted)) else _stars(r.stars),
                const Spacer(),
                Text(
                  [
                    if (r.orderId != null) context.trf('Order #{order}', {'order': r.orderId}),
                    context.tr(switch (r.rated) { 'buyer' => 'Buyer', 'farmer' => 'Farmer', 'mover' => 'Mover', _ => r.rated }),
                  ].join(' · '),
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                ),
              ],
            ),
            if (r.comment != null) ...[
              const SizedBox(height: 6),
              Text('"${r.comment}"'),
            ],
            if (r.commentState != null) ...[
              const SizedBox(height: 4),
              Text(
                context.trf('Comment: {state}', {'state': context.tr(_commentState(r))}),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: r.commentState == 'rejected' ? Colors.red.shade700 : AppColors.textMuted,
                ),
              ),
            ],
            if (r.commentState == 'rejected' && r.notShownReasonText != null)
              Text(
                '${context.tr(r.notShownReasonText!)}${r.notShownNote == null ? '' : ': ${r.notShownNote}'}',
                style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              ),
            if (r.canRewriteComment)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _rewrite(r),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  child: TrText('Rewrite comment', style: TextStyle(color: _accent)),
                ),
              ),
            if (!r.revealed)
              Text(
                context.tr('Hidden until they rate you, or the 7 days end.'),
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
          ]),
      ],
    );
  }
}
