import '../provider/DiscuzAndUserNotifier.dart';
import '../utility/reply_alert.dart';
import '../utility/reply_monitor.dart';
import 'PushServicePage.dart';

import 'dart:io';

import 'package:discuz_flutter/generated/l10n.dart';
import 'package:discuz_flutter/utility/PushServiceUtils.dart';
import 'package:discuz_flutter/utility/URLUtils.dart';
import 'package:discuz_flutter/utility/UserPreferencesUtils.dart';
import 'package:discuz_flutter/utility/VibrationUtils.dart';

import '../utility/reply_notifications.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:provider/provider.dart';
import 'package:settings_ui/settings_ui.dart';

import '../provider/UserPreferenceNotifierProvider.dart';
import '../utility/AppPlatformIcons.dart';

class SetPushNotificationPage extends StatefulWidget {
  const SetPushNotificationPage({super.key});
  @override
  State<SetPushNotificationPage> createState() => _SetPushNotificationState();
}

class _SetPushNotificationState extends State<SetPushNotificationPage> {
  bool allowPush = false;
  String deviceName = "";
  String packageId = "";
  PushTokenChannel? pushTokenChannel;

  Object? _session;
  bool _checking = false;
  bool _busy = false;
  ReplyAlert? _target;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final account = context.watch<DiscuzAndUserNotifier>();
    if (identical(_session, account.sessionIdentity)) return;
    _session = account.sessionIdentity;
    final user = account.user;
    _target = user == null ? null : ReplyAlert(user.discuz.baseURL, user.uid);
    _checking = false;
    _loadDeviceInformation();
  }

  Future<void> _loadDeviceInformation() async {
    final session = _session;
    final target = _target;
    final enabled = await UserPreferencesUtils.getPushPreference();
    final watching = target != null && await ReplyMonitor.enabled(target);
    if (!mounted || !identical(_session, session)) return;
    setState(() {
      allowPush = enabled;
      _checking = watching;
    });
    context.read<UserPreferenceNotifierProvider>().allowPush = enabled;
    if (enabled) await _loadToken();
  }

  Future<void> _loadToken() async {
    final channel = await PushServiceUtils.getPushToken();
    if (!mounted || !allowPush) return;
    setState(() {
      deviceName = channel?.deviceName ?? '';
      packageId = channel?.packageId ?? '';
      pushTokenChannel = channel;
    });
  }

  Future<void> _master(bool value) async {
    await UserPreferencesUtils.putPushPreference(value);
    try {
      if (!value) await ReplyMonitor.pause();
      await ReplyMonitor.schedule();
    } catch (_) {
      if (mounted) EasyLoading.showError(S.of(context).replyMonitorFailure);
    }
    if (!mounted) return;
    setState(() {
      allowPush = value;
      if (!value) pushTokenChannel = null;
    });
    context.read<UserPreferenceNotifierProvider>().allowPush = value;
    if (value) {
      await _loadToken();
      await ReplyMonitor.check(foreground: true);
    }
  }

  Future<void> _toggleMonitor(bool value) async {
    final target = _target;
    if (!allowPush || target == null || _busy) return;
    setState(() => _busy = true);
    try {
      await ReplyMonitor.configure(target, value);
    } catch (_) {
      if (mounted) EasyLoading.showError(S.of(context).replyMonitorFailure);
    } finally {
      final watching = await ReplyMonitor.enabled(target);
      if (mounted) {
        setState(() {
          if (target == _target) _checking = watching;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final registration = _target;
    return PlatformScaffold(
      iosContentPadding: true,
      appBar: PlatformAppBar(title: Text(S.of(context).pushNotification)),
      body: PlatformAdaptiveSettingsList(
        sections: [
          SettingsSection(
            tiles: [
              SettingsTile.switchTile(
                title: Text(S.of(context).pushNotificationEnable),
                description: Text(S.of(context).pushNotificationDescription),
                initialValue: allowPush,
                onToggle: (value) {
                  if (value) {
                    _triggerDialog();
                  } else {
                    _master(false);
                  }
                },
              ),
            ],
          ),
          if (allowPush && ReplyMonitor.supported && _target != null)
            SettingsSection(
              title: Text(
                '${context.read<DiscuzAndUserNotifier>().user!.username} · ${Uri.parse(_target!.site).host}',
              ),
              tiles: [
                SettingsTile.switchTile(
                  title: Text(S.of(context).replyMonitorTitle),
                  description: Text(S.of(context).replyMonitorHelp),
                  enabled: !_busy,
                  initialValue: _checking,
                  onToggle: _toggleMonitor,
                ),
                if (pushTokenChannel != null)
                  SettingsTile.navigation(
                    title: Text(S.of(context).replyRemoteTitle),
                    description: Text(S.of(context).replyRemoteHelp),
                    onPressed: (_) => Navigator.of(context).push(
                      platformPageRoute(
                        context: context,
                        builder: (_) =>
                            PushServicePage(registration: registration),
                      ),
                    ),
                  ),
              ],
            ),
          if (pushTokenChannel != null)
            SettingsSection(
              title: Text(S.of(context).pushInformation),
              tiles: [
                SettingsTile(
                  title: Text(S.of(context).pushDevice),
                  value: Text(deviceName),
                ),
                SettingsTile(
                  title: Text(S.of(context).pushPackageId),
                  value: Text(packageId),
                ),
                SettingsTile(
                  title: Text(S.of(context).pushChannel),
                  value: Text(
                    pushTokenChannel!.getLocalizedChannelName(context),
                  ),
                ),
                SettingsTile(
                  title: Text(S.of(context).pushLocale),
                  value: Text(Localizations.localeOf(context).languageCode),
                ),
              ],
            ),
          if (Platform.isAndroid && pushTokenChannel != null)
            CustomSettingsSection(
              child: Container(
                margin: EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                padding: EdgeInsets.symmetric(vertical: 4.0),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12.0),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                child: PlatformListTile(
                  title: Text(
                    S.of(context).pushServiceLimitedInChinaMainlandTitle,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    S.of(context).pushServiceLimitedInChinaMainlandSubtitle,
                    maxLines: 4,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimaryContainer
                          .withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ),
            ),
          SettingsSection(
            title: Text(S.of(context).legalInformation),
            tiles: [
              SettingsTile.navigation(
                title: Text(S.of(context).pushTermsOfService),
                leading: Icon(AppPlatformIcons(context).termsOfServiceOutlined),
                onPressed: (_) {
                  VibrationUtils.vibrateWithClickIfPossible();
                  URLUtils.launchURL(
                    "https://dhp.kidozh.com/document/user-terms-of-service",
                  );
                },
              ),
              SettingsTile.navigation(
                title: Text(S.of(context).pushPrivacyPolicy),
                leading: Icon(AppPlatformIcons(context).privacyPolicyOutlined),
                onPressed: (_) {
                  VibrationUtils.vibrateWithClickIfPossible();
                  URLUtils.launchURL(
                    "https://dhp.kidozh.com/document/user-privacy-policy",
                  );
                },
              ),
            ],
          ),
          SettingsSection(
            title: Text(S.of(context).pushHelpPages),
            tiles: [
              SettingsTile.navigation(
                title: Text(S.of(context).workProcedure),
                leading: Icon(PlatformIcons(context).helpOutline),
                onPressed: (_) {
                  VibrationUtils.vibrateWithClickIfPossible();
                  URLUtils.launchURL(
                    "https://dhp.kidozh.com/document/how-push-works",
                  );
                },
              ),
              SettingsTile.navigation(
                title: Text(S.of(context).authorizedSite),
                leading: Icon(PlatformIcons(context).checkMarkCircledOutline),
                onPressed: (_) {
                  VibrationUtils.vibrateWithClickIfPossible();
                  URLUtils.launchURL("https://dhp.kidozh.com/authorized-site");
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _triggerDialog() {
    showPlatformAlert(
      context: context,
      title: S.of(context).pushNotificationEnable,
      message: S.of(context).pushNotificationSubmittedContent,
      actions: [
        PlatformAlertAction(
          label: S.of(context).ok,
          isDefaultAction: true,
          onPressed: () async {
            VibrationUtils.vibrateWithClickIfPossible();
            final granted = await ReplyNotifications.requestPermission()
                .catchError((_) => false);
            if (!mounted) return;
            if (!granted) {
              EasyLoading.showInfo(
                S.of(context).pushNotificationPermissionNotAuthorized,
              );
            }
            await _master(granted);
          },
        ),
        PlatformAlertAction(
          label: S.of(context).cancel,
          isCancelAction: true,
          onPressed: () {
            VibrationUtils.vibrateWithClickIfPossible();
          },
        ),
      ],
    );
  }
}
