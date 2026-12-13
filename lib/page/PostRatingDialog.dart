import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../client/PostReviewClient.dart';
import '../entity/DiscuzError.dart';
import '../generated/l10n.dart';
import '../utility/PlatformAdaptiveWidgets.dart';
import '../utility/forum_error.dart';
import '../utility/rating_allowance_cache.dart';
import '../utility/rating_failure.dart';
import '../widget/ErrorCard.dart';

class PostRatingDialog extends StatefulWidget {
  final PostReviewClient client;
  final String? quotaKey;
  final int tid, pid, uid;
  final bool Function() sameAccount;
  const PostRatingDialog({
    super.key,
    required this.client,
    this.quotaKey,
    required this.tid,
    required this.pid,
    required this.uid,
    required this.sameAccount,
  });
  @override
  State<PostRatingDialog> createState() => _PostRatingDialogState();
}

class _PostRatingDialogState extends State<PostRatingDialog> {
  RatingForm? form;
  final controllers = <String, TextEditingController>{};
  final reason = TextEditingController();
  bool busy = true, notify = false;
  DiscuzError? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    var stage = 'validate';
    try {
      await widget.client.validate(
        widget.tid,
        widget.pid,
        widget.uid,
        widget.sameAccount,
      );
      stage = 'load_form';
      final result = await widget.client.ratingForm(widget.tid, widget.pid);
      if (!mounted || !widget.sameAccount()) return;
      form = result;
      if (widget.quotaKey != null)
        RatingAllowanceCache.remember(widget.quotaKey!, result);
      for (final credit in result.credits) {
        controllers[credit.field] = TextEditingController(text: '0');
      }
    } catch (e) {
      debugPrint('[PostRating] $stage: ${ratingFailureCode(e)}');
      if (mounted) {
        final strings = S.of(context);
        error = forumRequestError(
          strings,
          e,
          fallback: strings.postRatingUnavailable,
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (busy || form == null) return;
    final strings = S.of(context);
    const invalidScore = 'invalid_rating';
    final scores = <String, int>{};
    for (final c in form!.credits) {
      final score = int.tryParse(controllers[c.field]!.text.trim());
      if (score == null ||
          (score != 0 &&
              (score < c.min || score > c.max || score.abs() > c.remaining))) {
        setState(
          () => error = DiscuzError(invalidScore, strings.postRatingInvalid),
        );
        return;
      }
      scores[c.field] = score;
    }
    if (!scores.values.any((v) => v != 0)) {
      setState(
        () => error = DiscuzError(invalidScore, strings.postRatingInvalid),
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    var stage = 'validate';
    try {
      await widget.client.validate(
        widget.tid,
        widget.pid,
        widget.uid,
        widget.sameAccount,
      );
      stage = 'refresh_form';
      final fresh = await widget.client.ratingForm(widget.tid, widget.pid);
      if (!mounted || !widget.sameAccount()) return;
      if (widget.quotaKey != null)
        RatingAllowanceCache.remember(widget.quotaKey!, fresh);
      if (!form!.sameTerms(fresh)) {
        for (final c in fresh.credits) {
          controllers.putIfAbsent(
            c.field,
            () => TextEditingController(text: '0'),
          );
        }
        setState(() {
          form = fresh;
          error = DiscuzError('rating_changed', strings.postRatingChanged);
        });
        return;
      }
      stage = 'submit';
      await widget.client.rate(
        widget.tid,
        widget.pid,
        fresh,
        scores,
        reason.text.trim(),
        notify,
      );
      if (mounted && widget.sameAccount()) {
        if (widget.quotaKey != null)
          RatingAllowanceCache.remember(widget.quotaKey!, fresh, used: scores);
        Navigator.pop(context, true);
      }
    } catch (e) {
      debugPrint('[PostRating] $stage: ${ratingFailureCode(e)}');
      if (mounted) {
        setState(() {
          error = forumRequestError(
            strings,
            e,
            fallback: strings.postRatingUnavailable,
            submitted: stage == 'submit',
          );
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return PopScope(
      canPop: !busy,
      child: PlatformAlertDialog(
        glassBackgroundColor: CupertinoColors.systemBackground
            .resolveFrom(context)
            .withValues(alpha: .72),
        title: Text(s.postRate),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) const PlatformCircularProgressIndicator(),
            if (form != null) ...[
              for (final c in form!.credits)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${c.title}\n${c.min} ~ ${c.max} · ${s.postRatingRemaining}: ${c.remaining}',
                        ),
                      ),
                      SizedBox(
                        width: 72,
                        child: PlatformTextField(
                          controller: controllers[c.field],
                          enabled: !busy,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (form!.notice.isNotEmpty) Text(form!.notice),
              const SizedBox(height: 8),
              PlatformTextField(
                controller: reason,
                enabled: !busy,
                hintText: s.postRatingReason,
                maxLines: 2,
              ),
              Row(
                children: [
                  Expanded(child: Text(s.postRatingNotify)),
                  PlatformSwitch(
                    value: notify || form!.notifyRequired,
                    onChanged: busy || form!.notifyRequired
                        ? null
                        : (value) => setState(() => notify = value),
                  ),
                ],
              ),
            ],
            if (error case final failure?)
              ErrorCard(failure, null, largeSize: false),
          ],
        ),
        actions: [
          PlatformDialogAction(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(s.cancel),
          ),
          PlatformDialogAction(
            onPressed: busy || form == null ? null : submit,
            child: Text(s.forumConfirm),
          ),
        ],
      ),
    );
  }
}
