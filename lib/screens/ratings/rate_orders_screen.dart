import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../localization/app_phrases.dart';
import '../../services/auth_service.dart';
import '../../services/ratings_service.dart';

/// The signed-in role's colour: Farmer green, Buyer orange, Logistics blue.
Color ratingAccent() {
  if (AuthService.isLogisticsSession) return const Color(0xFF0277BD);
  if (AuthService.isBusinessSession) return const Color(0xFFF57C00);
  return const Color(0xFF2E7D32);
}

String _roleWord(String rated) => switch (rated) {
      'buyer' => 'Buyer',
      'farmer' => 'Farmer',
      'mover' => 'Mover',
      _ => rated,
    };

/// Opens the rating screen for [orders]. [due] is the Ratings Due screen
/// (with Skip all and Later); otherwise it rates the Orders given.
Future<void> openRateOrders(BuildContext context, List<OrderToRate> orders, {bool due = false}) {
  return Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => RateOrdersScreen(orders: orders, due: due)),
  );
}

/// Opens the rating screen for one Order (loaded from the server).
Future<void> openRateOrder(BuildContext context, int orderId) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await RatingsService.order(orderId);
  if (!context.mounted) return;
  final order = result.data;
  if (!result.success || order == null) {
    messenger?.showSnackBar(SnackBar(content: TrText(result.message.isEmpty ? 'Couldn\'t open the rating.' : result.message)));
    return;
  }
  await openRateOrders(context, [order]);
}

/// Rate the people on Completed Orders, or skip them (capstone tickets 37
/// and 40). A Rating is of a person on an Order, never of the app: this
/// screen never asks for a store review.
class RateOrdersScreen extends StatefulWidget {
  final List<OrderToRate> orders;
  final bool due;

  const RateOrdersScreen({super.key, required this.orders, this.due = false});

  @override
  State<RateOrdersScreen> createState() => _RateOrdersScreenState();
}

class _Draft {
  int? stars;
  bool noOpinion = false;
  final TextEditingController comment = TextEditingController();

  bool get hasAnswer => noOpinion || (stars != null && stars! > 0);
}

class _RateOrdersScreenState extends State<RateOrdersScreen> {
  late List<OrderToRate> _orders = [...widget.orders]
    ..sort((a, b) => (b.completedAt ?? DateTime(0)).compareTo(a.completedAt ?? DateTime(0)));
  final Map<String, _Draft> _drafts = {};
  final Set<int> _saving = {};
  bool _skippingAll = false;

  Color get _accent => ratingAccent();

  _Draft _draft(int orderId, RatePerson p) => _drafts.putIfAbsent('$orderId/${p.rated}', () {
        final d = _Draft();
        final r = p.rating;
        if (r != null) {
          d.stars = r.stars;
          d.noOpinion = r.noOpinion;
          d.comment.text = r.comment ?? '';
        }
        return d;
      });

  @override
  void dispose() {
    for (final d in _drafts.values) {
      d.comment.dispose();
    }
    super.dispose();
  }

  String _day(DateTime? d) => d == null ? '' : DateFormat('EEE, MMM d').format(d);

  void _say(String text) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: TrText(text)));
  }

  /// People on [o] whose answer can still be given or changed.
  List<RatePerson> _editable(OrderToRate o) => [
        for (final p in o.people)
          if (p.canAnswer && (p.rating == null || p.rating!.canChange)) p,
      ];

  Future<void> _save(OrderToRate o) async {
    final people = [
      for (final p in _editable(o))
        if (_draft(o.orderId, p).hasAnswer) p,
    ];
    if (people.isEmpty) {
      _say('Choose stars or No opinion first.');
      return;
    }
    setState(() => _saving.add(o.orderId));
    String? problem;
    for (final p in people) {
      final d = _draft(o.orderId, p);
      final r = await RatingsService.give(
        o.orderId,
        p.rated,
        stars: d.noOpinion ? null : d.stars,
        comment: d.noOpinion ? null : d.comment.text,
        noOpinion: d.noOpinion,
      );
      if (!r.success) problem ??= r.message;
    }
    await _reload(o.orderId);
    if (!mounted) return;
    setState(() => _saving.remove(o.orderId));
    _say(problem ?? 'Thank you! Your rating was saved.');
    _closeIfDone();
  }

  Future<void> _reload(int orderId) async {
    final r = await RatingsService.order(orderId);
    if (!mounted || r.data == null) return;
    final fresh = r.data!;
    setState(() {
      _drafts.removeWhere((k, _) => k.startsWith('$orderId/'));
      final i = _orders.indexWhere((o) => o.orderId == orderId);
      if (i < 0) return;
      // On the Ratings Due screen an Order leaves once everyone is answered.
      if (widget.due && fresh.waiting.isEmpty) {
        _orders.removeAt(i);
      } else {
        _orders[i] = fresh;
      }
    });
  }

  void _closeIfDone() {
    if (widget.due && _orders.isEmpty && mounted) Navigator.of(context).maybePop();
  }

  /// "Skip Order #12?" / "Skip all 3 Orders?": Rate now and Skip look the
  /// same; Back is Rate now.
  Future<bool> _confirmSkip({int? orderId, int? count}) async {
    final title = orderId != null
        ? context.trf('Skip Order #{order}?', {'order': orderId})
        : context.trf('Skip all {count} Orders?', {'count': count});
    final text = orderId != null
        ? context.trf('A skip is final. You can\'t rate Order #{order} later.', {'order': orderId})
        : context.trf('A skip is final. You can\'t rate these {count} Orders later.', {'count': count});
    final answer = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        ButtonStyle style() => OutlinedButton.styleFrom(
              foregroundColor: _accent,
              side: BorderSide(color: _accent),
              minimumSize: const Size(0, 48),
            );
        return AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            OutlinedButton(
              autofocus: true,
              style: style(),
              onPressed: () => Navigator.pop(ctx, false),
              child: const TrText('Rate now'),
            ),
            OutlinedButton(style: style(), onPressed: () => Navigator.pop(ctx, true), child: const TrText('Skip')),
          ],
        );
      },
    );
    return answer == true;
  }

  Future<void> _skipOrder(OrderToRate o) async {
    if (!await _confirmSkip(orderId: o.orderId)) return;
    setState(() => _saving.add(o.orderId));
    final r = await RatingsService.skipOrder(o.orderId);
    if (!mounted) return;
    setState(() => _saving.remove(o.orderId));
    if (!r.success) {
      _say(r.message);
      return;
    }
    if (widget.due) {
      setState(() => _orders.removeWhere((x) => x.orderId == o.orderId));
      _closeIfDone();
    } else {
      await _reload(o.orderId);
    }
  }

  Future<void> _skipAll() async {
    final count = _orders.length;
    if (!await _confirmSkip(count: count)) return;
    setState(() => _skippingAll = true);
    final r = await RatingsService.skipAll();
    if (!mounted) return;
    setState(() => _skippingAll = false);
    if (!r.success) {
      _say(r.message);
      return;
    }
    setState(() => _orders = [...?r.data]);
    _closeIfDone();
  }

  void _later() {
    RatingsDue.later(_orders.map((o) => o.orderId));
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accent;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && widget.due) RatingsDue.later(_orders.map((o) => o.orderId));
      },
      child: Scaffold(
        backgroundColor: AppColors.surface,
        appBar: AppBar(
          backgroundColor: AppColors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios, color: Colors.grey, size: 20),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => widget.due ? _later() : Navigator.maybePop(context),
          ),
          titleSpacing: 0,
          title: TrText(
            widget.due ? 'Rate your Completed Orders' : 'Rate this Order',
            style: TextStyle(color: accent, fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        body: SafeArea(
          child: _orders.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: TrText('Nothing to rate right now.', style: TextStyle(color: AppColors.textMuted)),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    if (widget.due)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TrText(
                          'Rate the people on your Completed Orders, or skip them, to keep using AniHatid. '
                          'Ratings help everyone find people they can trust.',
                          style: TextStyle(color: AppColors.textMuted, height: 1.35),
                        ),
                      ),
                    for (final o in _orders) _orderCard(o, accent),
                    if (widget.due) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _skippingAll ? null : _skipAll,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: accent,
                                side: BorderSide(color: accent),
                                minimumSize: const Size(0, 48),
                              ),
                              child: Text(
                                _orders.length == 1
                                    ? context.tr('Skip all 1 Order')
                                    : context.trf('Skip all {count} Orders', {'count': _orders.length}),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextButton(
                              onPressed: _later,
                              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                              child: TrText('Later', style: TextStyle(color: AppColors.textMuted)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }

  Widget _orderCard(OrderToRate o, Color accent) {
    final kg = o.quantityKg;
    final what = [
      if (kg != null) '${kg % 1 == 0 ? kg.toStringAsFixed(0) : kg.toStringAsFixed(1)} kg',
      if (o.cropName != null) o.cropName!,
    ].join(' ');
    final editable = _editable(o);
    final saving = _saving.contains(o.orderId);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            what.isEmpty
                ? context.trf('Order #{order}', {'order': o.orderId})
                : context.trf('Order #{order} · {what}', {'order': o.orderId, 'what': what}),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          if (o.rateBy != null) ...[
            const SizedBox(height: 2),
            Text(
              o.open
                  ? context.trf('Rate by {day}', {'day': _day(o.rateBy)})
                  : context.tr('The 7 days to rate this Order have ended.'),
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
          ],
          for (final p in o.people) _personRow(o, p, accent),
          if (editable.isNotEmpty) ...[
            if (o.waiting.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                context.trf('Your rating stays hidden until they rate you, or until {day} ends.', {'day': _day(o.rateBy)}),
                style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 10),
            ElevatedButton(
              onPressed: saving ? null : () => _save(o),
              style: ElevatedButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  // Everyone answered: the button only changes a saved rating.
                  : TrText(o.waiting.isEmpty ? 'Save changes' : 'Save', style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            if (o.open && o.waiting.isNotEmpty)
              TextButton(
                onPressed: saving ? null : () => _skipOrder(o),
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                child: TrText('Skip this Order', style: TextStyle(color: AppColors.textMuted)),
              ),
          ],
        ],
      ),
    );
  }

  Widget _personRow(OrderToRate o, RatePerson p, Color accent) {
    final rating = p.rating;
    final locked = !p.canAnswer || (rating != null && !rating.canChange);
    final d = _draft(o.orderId, p);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.trf('{role}: {name}', {'role': context.tr(_roleWord(p.rated)), 'name': p.name}),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          if (locked)
            _answerText(rating)
          else ...[
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    tooltip: context.trf('{count} stars', {'count': i}),
                    onPressed: () => setState(() {
                      d.stars = i;
                      d.noOpinion = false;
                    }),
                    icon: Icon(
                      !d.noOpinion && (d.stars ?? 0) >= i ? Icons.star_rounded : Icons.star_border_rounded,
                      color: Colors.amber.shade700,
                      size: 32,
                    ),
                  ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const TrText('No opinion'),
                  selected: d.noOpinion,
                  selectedColor: accent.withValues(alpha: 0.15),
                  onSelected: (on) => setState(() {
                    d.noOpinion = on;
                    if (on) d.stars = null;
                  }),
                ),
              ],
            ),
            if (!d.noOpinion && (d.stars ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: TextField(
                  controller: d.comment,
                  maxLength: 500,
                  maxLines: 2,
                  minLines: 1,
                  decoration: InputDecoration(
                    hintText: context.tr('Comment (optional)'),
                    counterText: '',
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: accent, width: 1.6),
                    ),
                  ),
                ),
              ),
            if (rating?.commentState == 'pending')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: TrText('Comment: waiting for Staff', style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
              ),
            // Saved, not shown yet: it can still be changed until then.
            if (rating != null && !rating.revealed)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  const Icon(Icons.check_circle_outline, size: 15, color: Color(0xFF2E7D32)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      context.trf(
                        'Saved. Hidden until the {role} rates you, or until {day} ends. You can change it until then.',
                        {'role': context.tr(_roleWord(p.rated)).toLowerCase(), 'day': _day(o.rateBy)},
                      ),
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                    ),
                  ),
                ]),
              ),
          ],
        ],
      ),
    );
  }

  Widget _answerText(MyRating? r) {
    if (r == null) {
      return TrText('Not rated', style: TextStyle(color: AppColors.textMuted));
    }
    if (r.noOpinion) return TrText('No opinion', style: TextStyle(color: AppColors.textMuted));
    return Row(
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(i <= (r.stars ?? 0) ? Icons.star_rounded : Icons.star_border_rounded, color: Colors.amber.shade700, size: 22),
        if (r.revealed) ...[
          const SizedBox(width: 8),
          // Both answered: the rating is shown and can no longer change.
          Flexible(
            child: TrText('Shown to them (final)', style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
          ),
        ],
      ],
    );
  }
}

/// One line about another person's Ratings: "★ 4.3 (7 ratings)", or
/// "New: fewer than 3 ratings" while the server shows no average.
class RatingSummaryLine extends StatelessWidget {
  final RatingSummary? summary;
  final String who;

  const RatingSummaryLine({super.key, required this.summary, this.who = ''});

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final avg = s?.average;
    final text = avg == null
        // The server shows an average only from 3 revealed Ratings.
        ? context.tr('New: rating shows after 3 ratings')
        : context.trf('{average} ★ ({count} ratings)', {'average': avg.toStringAsFixed(1), 'count': s!.count});
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.star_rounded, size: 17, color: avg == null ? Colors.grey : Colors.amber.shade700),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            who.isEmpty ? text : '${context.tr(who)}: $text',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }
}

/// The latest approved comments of a rating summary ("from a Buyer",
/// never a name). Shows nothing when there are none.
class RatingCommentsCard extends StatelessWidget {
  final RatingSummary? summary;

  const RatingCommentsCard({super.key, required this.summary});

  @override
  Widget build(BuildContext context) {
    final s = summary;
    if (s == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.star_rounded, color: Colors.amber.shade700),
            const SizedBox(width: 6),
            const Expanded(child: TrText('Ratings', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
          ]),
          const SizedBox(height: 6),
          RatingSummaryLine(summary: s),
          if (s.comments.isEmpty) ...[
            const SizedBox(height: 8),
            TrText('No comments yet.', style: TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
          ],
          for (final c in s.comments) ...[
            const Divider(height: 20),
            Row(children: [
              for (var i = 1; i <= 5; i++)
                Icon(
                  i <= (c.stars ?? 0) ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 15,
                  color: Colors.amber.shade700,
                ),
              const SizedBox(width: 8),
              Flexible(
                child: TrText(
                  'From {who}',
                  values: {'who': context.tr(c.from)},
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ),
            ]),
            const SizedBox(height: 4),
            Text(c.comment, style: const TextStyle(fontSize: 13.5, height: 1.35)),
          ],
        ],
      ),
    );
  }
}

/// Opens the Ratings Due screen when [RatingsDue.show] gets Orders, and
/// checks again when the app comes back from the background. Placed above
/// the app's Navigator.
class RatingsDueListener extends StatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  const RatingsDueListener({super.key, required this.navigatorKey, required this.child});

  @override
  State<RatingsDueListener> createState() => _RatingsDueListenerState();
}

class _RatingsDueListenerState extends State<RatingsDueListener> with WidgetsBindingObserver {
  bool _open = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RatingsDue.show.addListener(_onShow);
  }

  @override
  void dispose() {
    RatingsDue.show.removeListener(_onShow);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) RatingsDue.check();
  }

  Future<void> _onShow() async {
    final orders = RatingsDue.show.value;
    if (orders == null || orders.isEmpty || _open) return;
    final nav = widget.navigatorKey.currentState;
    if (nav == null) return;
    _open = true;
    RatingsDue.show.value = null;
    try {
      await nav.push(MaterialPageRoute(builder: (_) => RateOrdersScreen(orders: orders, due: true)));
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
