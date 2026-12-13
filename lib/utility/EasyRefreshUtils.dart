import 'package:easy_refresh/easy_refresh.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart' show Theme;
import 'package:provider/provider.dart';

import '../JsonResult/BaseResult.dart';
import '../entity/DiscuzError.dart';
import '../entity/User.dart';
import '../generated/l10n.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import 'forum_error.dart';

class EasyRefreshUtils {
  static DiscuzError? responseError(
    BuildContext context,
    BaseResult result,
    User? user,
    int memberUid,
  ) {
    final strings = S.of(context);
    final apiError = forumResponseError(strings, result);
    if (user != null &&
        (apiError == null
            ? memberUid != user.uid
            : forumRequiresSignIn(apiError.key))) {
      return _expired(strings, user);
    }
    return apiError;
  }

  static DiscuzError requestError(BuildContext context, Object error) {
    final strings = S.of(context);
    final failure = forumRequestError(strings, error);
    final user = context.read<DiscuzAndUserNotifier?>()?.user;
    return user != null && forumRequiresSignIn(failure.key)
        ? _expired(strings, user)
        : failure;
  }

  static DiscuzError _expired(S strings, User user) => DiscuzError(
    strings.userExpiredTitle(user.username),
    strings.userExpiredSubtitle,
    errorType: ErrorType.userExpired,
  );

  static Header i18nClassicHeader(
    BuildContext context, {
    IndicatorPosition position = IndicatorPosition.above,
    bool safeArea = true,
  }) {
    if (isCupertino(context)) {
      return CupertinoHeader(
        position: position == IndicatorPosition.above
            ? IndicatorPosition.behind
            : position,
        safeArea: safeArea,
        foregroundColor: CupertinoColors.secondaryLabel.resolveFrom(context),
        userWaterDrop: false,
        hapticFeedback: true,
      );
    }
    final theme = Theme.of(context);
    return ClassicHeader(
      position: position,
      safeArea: safeArea,
      iconTheme: theme.iconTheme,
      textStyle: theme.textTheme.titleMedium,
      messageStyle: theme.textTheme.bodySmall,
      dragText: S.of(context).easyRefreshClassicHeaderDragText,
      armedText: S.of(context).easyRefreshClassicHeaderArmedText,
      readyText: S.of(context).easyRefreshClassicHeaderReadyText,
      processingText: S.of(context).easyRefreshClassicHeaderProcessingText,
      processedText: S.of(context).easyRefreshClassicHeaderProcessedText,
      noMoreText: S.of(context).easyRefreshClassicHeaderNoMoreText,
      failedText: S.of(context).easyRefreshClassicHeaderFailedText,
      messageText: S.of(context).easyRefreshClassicHeaderMessageText,
    );
  }

  static Footer i18nClassicFooter(
    BuildContext context, {
    bool safeArea = true,
  }) {
    if (isCupertino(context)) {
      return CupertinoFooter(
        safeArea: safeArea,
        foregroundColor: CupertinoColors.secondaryLabel.resolveFrom(context),
        userWaterDrop: false,
        emptyWidget: const SizedBox.shrink(),
      );
    }
    final theme = Theme.of(context);
    return ClassicFooter(
      safeArea: safeArea,
      iconTheme: theme.iconTheme,
      textStyle: theme.textTheme.titleMedium,
      messageStyle: theme.textTheme.bodySmall,
      dragText: S.of(context).easyRefreshClassicFooterDragText,
      armedText: S.of(context).easyRefreshClassicFooterArmedText,
      readyText: S.of(context).easyRefreshClassicFooterReadyText,
      processingText: S.of(context).easyRefreshClassicFooterProcessingText,
      processedText: S.of(context).easyRefreshClassicFooterProcessedText,
      noMoreText: S.of(context).easyRefreshClassicFooterNoMoreText,
      failedText: S.of(context).easyRefreshClassicFooterFailedText,
      messageText: S.of(context).easyRefreshClassicFooterMessageText,
    );
  }
}
