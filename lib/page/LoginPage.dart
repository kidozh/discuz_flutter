import 'package:discuz_flutter/utility/password_store_recovery.dart';
import 'dart:developer';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:discuz_flutter/client/MobileApiClient.dart';
import 'package:discuz_flutter/database/AppDatabase.dart';
import 'package:discuz_flutter/entity/Discuz.dart';
import 'package:discuz_flutter/entity/DiscuzError.dart';
import 'package:discuz_flutter/generated/l10n.dart';
import 'package:discuz_flutter/page/LoginByWebviewPage.dart';
import 'package:discuz_flutter/provider/DiscuzAndUserNotifier.dart';
import 'package:discuz_flutter/utility/AppPlatformIcons.dart';
import 'package:discuz_flutter/utility/NetworkUtils.dart';
import 'package:discuz_flutter/utility/SecureStorageUtils.dart';
import 'package:discuz_flutter/utility/VibrationUtils.dart';
import 'package:discuz_flutter/widget/CaptchaWidget.dart';
import 'package:discuz_flutter/widget/ErrorCard.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:discuz_flutter/utility/PlatformAdaptiveWidgets.dart';
import 'package:form_validator/form_validator.dart';
import 'package:provider/provider.dart';

import '../entity/DiscuzAuthentication.dart';
import '../utility/forum_error.dart';

class LoginPage extends StatelessWidget {
  late final Discuz discuz;
  String? accountName;

  LoginPage(this.discuz, this.accountName);

  @override
  Widget build(BuildContext context) {
    ModalRoute<Object?>? route = ModalRoute.of(context);
    return PlatformScaffold(
        iosContentPadding: true,
        iosContentBottomPadding: true,
        appBar: PlatformAppBar(
          title: Text(discuz.siteName),
          cupertino: (context, platform) => CupertinoNavigationBarData(
              previousPageTitle: (route != null &&
                      route is CupertinoPageRoute<dynamic> &&
                      route.previousTitle.value != null)
                  ? route.previousTitle.value
                  : Provider.of<DiscuzAndUserNotifier>(context, listen: false)
                      .discuz
                      ?.siteName),
        ),
        body: LoginForumFieldStatefulWidget(discuz, accountName));
  }
}

class LoginForumFieldStatefulWidget extends StatefulWidget {
  late final Discuz discuz;
  String? accountName;

  final Dio? dio;

  LoginForumFieldStatefulWidget(this.discuz, this.accountName, {this.dio});
  @override
  _LoginFormFieldState createState() {
    return _LoginFormFieldState(discuz, accountName);
  }
}

enum LoginResultStatus { idle, loading }

class _LoginFormFieldState extends State<LoginForumFieldStatefulWidget> {
  late final Discuz discuz;
  String? accountName;
  LoginResultStatus _loginState = LoginResultStatus.idle;
  final _formKey = GlobalKey<FormState>();
  DiscuzError? error = null;

  final TextEditingController _accountController = new TextEditingController();
  final TextEditingController _passwdController = new TextEditingController();
  final CaptchaController _captchaController =
      new CaptchaController(new CaptchaFields("", "login", ""));
  bool canAuthenticate = false;
  bool _rememberPassword = true;
  bool _autofillInProgress = false;
  bool _browserVerificationRequired = false;

  _LoginFormFieldState(this.discuz, this.accountName) {}

  @override
  void initState() {
    super.initState();
    if (accountName != null) {
      _accountController.text = accountName!;
    }

    NetworkUtils.addCookieManager(_dio, cookieJar);
    _checkWithAuthentication();
  }

  Future<void> _checkWithAuthentication() async {
    // After checking support, keep the automatic verification/autofill flow.
    try {
      final canAuth = await SecureStorageUtils.canAuthenticated();
      if (!mounted) return;
      setState(() {
        canAuthenticate = canAuth;
        _rememberPassword = canAuth;
      });
      if (canAuth) await _authWithSystemAndAutoFill();
    } catch (_) {
      if (mounted) setState(() => canAuthenticate = false);
    }
  }

  Future<void> _authWithSystemAndAutoFill() async {
    if (_autofillInProgress || !mounted) return;
    _autofillInProgress = true;
    try {
      bool canAuth = await SecureStorageUtils.canAuthenticated();

      if (canAuth) {
        bool isAuthed =
            await SecureStorageUtils.authenticateWithSystem(context);

        if (!mounted) return;
        if (isAuthed) {
          // check into system
          final discuzAuthentificationDao =
              await openPasswordStoreWithRecovery(context);
          if (discuzAuthentificationDao == null) return;
          if (!mounted) return;
          final discuzDao = await AppDatabase.getDiscuzDao();
          if (!mounted) return;
          final scoped = discuzAuthentificationDao
              .getDiscuzAuthenticationListByHost(discuz.siteIdentity);
          final discuzAuthentificationList = scoped.isNotEmpty ||
                  !discuz.isSameSite(discuzDao.findDiscuzByRealHost(discuz.host))
              ? scoped
              : discuzAuthentificationDao.getDiscuzAuthenticationListByHost(discuz.host);
          log("The list of authentification ${discuzAuthentificationList.length}");
          if (discuzAuthentificationList.length == 1) {
            // only one element in authentication
            DiscuzAuthentication discuzAuthentification =
                discuzAuthentificationList.first;
            _autoFillLoginForm(discuzAuthentification.account,
                discuzAuthentification.password);
          } else if (discuzAuthentificationList.isEmpty) {
            EasyLoading.showInfo(S.of(context).noAuthenticationFoundInApp);
          } else {
            // multiple choices
            _showAutoFillDialog(discuzAuthentificationList);
          }
        } else {
          EasyLoading.showError(S.of(context).unableToAuthenticate);
        }
      }
    } catch (_) {
      if (!mounted) return;
      EasyLoading.showError(S.of(context).savedPasswordsUnavailable);
    } finally {
      _autofillInProgress = false;
    }
  }

  Future<void> _autoFillLoginForm(String account, String password) async {
    // first of all set it
    _accountController.text = account;
    _passwdController.text = password;
    EasyLoading.showSuccess(S.of(context).autoFillUsername(account));
    VibrationUtils.vibrateSuccessfullyIfPossible();
  }

  Future<void> _showAutoFillDialog(
      List<DiscuzAuthentication> discuzAuthenticationList) async {
    // cupertino comes first
    showPlatformModalSheet(
        context: context,
        builder: (sheetContext) => SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.62,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                      child: Column(
                        children: [
                          Text(
                            S.of(context).autofillDialogTitle,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            S.of(context).autofillDialogSubtitle,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final authentication in discuzAuthenticationList)
                            PlatformListTile(
                              title: Text(authentication.account),
                              leading: const Icon(CupertinoIcons.person),
                              trailing: const Icon(CupertinoIcons.forward),
                              onTap: () {
                                VibrationUtils.vibrateWithClickIfPossible();
                                _autoFillLoginForm(
                                  authentication.account,
                                  authentication.password,
                                );
                                Navigator.of(sheetContext).pop();
                              },
                            ),
                        ],
                      ),
                    ),
                    PlatformTextButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: Text(S.of(context).cancel),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ));
  }

  Future<void> _saveAuthentificationToSecureDatabase(
    String account,
    String password,
  ) async {
    try {
      if (!mounted) return;
      final discuzAuthentificationDao = await openPasswordStoreWithRecovery(
        context,
      );
      if (discuzAuthentificationDao == null) return;
      DiscuzAuthentication discuzAuthentification = DiscuzAuthentication();
      discuzAuthentification.account = account;
      discuzAuthentification.password = password;
      discuzAuthentification.discuz_host = discuz.siteIdentity;
      discuzAuthentification.updateTime = DateTime.now();
      await discuzAuthentificationDao.insertDiscuzAuthentication(
        discuzAuthentification,
      );
    } catch (_) {
      if (mounted) EasyLoading.showError(S.of(context).passwordSaveFailed);
    }
  }

  late final Dio _dio = widget.dio ?? (NetworkUtils.getDio()
    ..options.connectTimeout = const Duration(seconds: 20)
    ..options.receiveTimeout = const Duration(seconds: 20));
  final CookieJar cookieJar = CookieJar();

  @override
  void dispose() {
    _captchaController.dispose();
    if (widget.dio == null) _dio.close(force: true);
    _accountController.dispose();
    _passwdController.dispose();
    super.dispose();
  }

  Future<void> _verifyAccountAndPassword() async {
    if (_loginState == LoginResultStatus.loading ||
        _browserVerificationRequired ||
        _formKey.currentState?.validate() != true) {
      return;
    }
    final selection = context.read<DiscuzAndUserNotifier>();
    final session = selection.sessionIdentity;
    final account = _accountController.text;
    final password = _passwdController.text;
    final loginOrigin = Uri.parse(discuz.getBaseURLWithAfterfix());
    var submittedCaptcha = false;
    setState(() {
      _loginState = LoginResultStatus.loading;
      error = null;
    });

    try {
      await _captchaController.waitForCheck();
      if (!mounted ||
          account != _accountController.text ||
          password != _passwdController.text) {
        return;
      }
      if (_captchaController.requiresBrowser) {
        _requireBrowserVerification('forum_security_challenge');
        return;
      }
      final fields = _captchaController.value;
      final hash = fields?.captchaFormHash ?? '';
      final verification = fields?.verification.trim() ?? '';
      final answer = fields?.answer.trim() ?? '';
      if (_captchaController.requiresVerification && hash.isEmpty) {
        _requireBrowserVerification('forum_security_challenge');
        return;
      }
      if (hash.isNotEmpty &&
          fields?.requiresImage == true &&
          verification.isEmpty) {
        EasyLoading.showError(S.of(context).captchaRequired);
        return;
      }
      if (fields?.requiresAnswer == true && answer.isEmpty) {
        EasyLoading.showError(S.of(context).forumSecurityAnswer);
        return;
      }

      submittedCaptcha = hash.isNotEmpty;
      final imageHash = fields?.requiresImage == true ? hash : '';
      final result = await MobileApiClient(_dio, baseUrl: discuz.baseURL)
          .sendLoginRequest(
            account,
            password,
            imageHash,
            imageHash.isNotEmpty ? 'member::logging' : '',
            verification,
            questionHash: fields?.requiresAnswer == true ? hash : null,
            answer: fields?.requiresAnswer == true ? answer : null,
          );
      if (!mounted) return;
      if (forumMessageKey(result.errorResult?.key ?? '') != 'login_succeed') {
        final strings = S.of(context);
        _showLoginFailure(
          forumResponseError(strings, result) ??
              forumRequestError(strings, const FormatException()),
          submittedCaptcha,
        );
        return;
      }
      if (discuz.isSameSite(selection.discuz) &&
          !identical(session, selection.sessionIdentity)) {
        return;
      }

      final user = result.loginVariables.getUser(discuz);
      if (user.uid <= 0) {
        throw const FormatException('Login response is missing the account');
      }
      _captchaController.reloadCaptcha(requiredByServer: false);
      try {
        final dao = await AppDatabase.getUserDao();
        final stored = dao.findUsersByDiscuzAndUid(discuz, user.uid);
        if (stored == null) {
          await dao.insert(user);
        } else {
          await dao.insertWithKey(stored.key, user);
        }
        final cookies = await cookieJar.loadForRequest(loginOrigin);
        await NetworkUtils.replacePersistentCookiesForUser(
          user,
          loginOrigin,
          cookies,
        );
      } catch (_) {
        await cookieJar.deleteAll();
        rethrow;
      }
      if (!mounted) return;
      EasyLoading.showSuccess(
        S.of(context).signInSuccessTitle(user.username, discuz.siteName),
      );
      if (_rememberPassword) {
        await _saveAuthentificationToSecureDatabase(account, password);
      }
      if (!mounted) return;
      selection.setUser(user, expectedSession: session);
      Navigator.pop(context);
    } catch (failure) {
      if (mounted) {
        VibrationUtils.vibrateErrorIfPossible();
        _showLoginFailure(
          forumRequestError(S.of(context), failure),
          submittedCaptcha,
        );
      }
    } finally {
      if (mounted) setState(() => _loginState = LoginResultStatus.idle);
    }
  }

  void _showLoginFailure(DiscuzError failure, bool submittedCaptcha) {
    final needsBrowser = {
      'login_seccheck2',
      'login_question_empty',
      'login_question_invalid',
      'forum_security_challenge',
    }.contains(failure.key);
    if (needsBrowser) {
      _requireBrowserVerification(failure.key);
      return;
    }
    if (submittedCaptcha ||
        const {
          'submit_seccode_invalid',
          'submit_secqaa_invalid',
        }.contains(failure.key)) {
      _captchaController.reloadCaptcha(requiredByServer: true);
    }
    setState(() => error = failure);
  }

  void _requireBrowserVerification(String key) {
    _captchaController.reloadCaptcha(requiredByServer: false);
    setState(() {
      _browserVerificationRequired = true;
      error = DiscuzError(key, S.of(context).loginBrowserVerificationRequired);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          key: const ValueKey('login-form-scroll'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 8.0),
          child: Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // title and page
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 24.0,
                    ),
                    child: Center(
                      child: CachedNetworkImage(
                        height: 96,
                        fit: BoxFit.contain,
                        imageUrl: discuz.getDiscuzAvatarURL(),
                        progressIndicatorBuilder:
                            (context, url, downloadProgress) =>
                                PlatformCircularProgressIndicator(
                                  value: downloadProgress.progress,
                                ),
                        errorWidget: (context, url, error) => PlatformListTile(
                          title: Text(discuz.siteName),
                          subtitle: Text(discuz.baseURL),
                          leading: CircleAvatar(
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .primary,
                            child: Text(
                              discuz.siteName.length != 0
                                  ? discuz.siteName[0].toUpperCase()
                                  : S.of(context).anonymous,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // input fields
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    decoration: isCupertino(context)
                        ? BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            color: Theme.of(context).disabledColor
                                .withOpacity(0.1),
                          )
                        : null,
                    child: Column(
                      children: [
                        PlatformTextFormField(
                          autofillHints: [AutofillHints.username],
                          controller: _accountController,
                          hintText: S.of(context).account,
                          material: (context, platform) {
                            return MaterialTextFormFieldData(
                              decoration: InputDecoration(
                                labelText: S.of(context).account,
                                hintText: S.of(context).account,
                                prefixIcon: Icon(Icons.account_circle),
                              ),
                            );
                          },
                          cupertino: (context, platform) {
                            return CupertinoTextFormFieldData(
                              prefix: Text(S.of(context).account),
                              decoration: BoxDecoration(),
                            );
                          },
                          validator: ValidationBuilder().required().build(),
                        ),
                        if (isCupertino(context)) Divider(),
                        PlatformTextFormField(
                          autofillHints: [AutofillHints.password],
                          controller: _passwdController,
                          hintText: S.of(context).password,
                          material: (context, platform) {
                            return MaterialTextFormFieldData(
                              decoration: InputDecoration(
                                labelText: S.of(context).password,
                                prefixIcon: Icon(Icons.vpn_key),
                              ),
                            );
                          },
                          cupertino: (context, platform) {
                            return CupertinoTextFormFieldData(
                              prefix: Text(S.of(context).password),
                              decoration: BoxDecoration(),
                            );
                          },
                          obscureText: true,
                          validator: ValidationBuilder().required().build(),
                        ),
                      ],
                    ),
                  ),

                  if (!_browserVerificationRequired)
                    CaptchaWidget(
                      _dio,
                      discuz,
                      null,
                      "login",
                      captchaController: _captchaController,
                      checkOnMount: true,
                    ),
                  if (error != null)
                    Column(
                      children: [
                        ErrorCard(
                          error!,
                          _browserVerificationRequired
                              ? null
                              : _verifyAccountAndPassword,
                          largeSize: false,
                        ),
                      ],
                    ),
                  // remember part
                  if (canAuthenticate)
                    Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: 8.0,
                        horizontal: 4.0,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: RichText(
                              text: TextSpan(
                                style: Theme.of(context).textTheme.bodyMedium,
                                text: S.of(context).rememeberPasswordInApp,
                                children: [
                                  TextSpan(
                                    text:
                                        " " +
                                        S
                                            .of(context)
                                            .rememberPasswordInAppDetail,
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                                    recognizer: TapGestureRecognizer()
                                      ..onTap = () {
                                        VibrationUtils.vibrateWithClickIfPossible();
                                        _showAuthenticationDialog();
                                      },
                                  ),
                                ],
                              ),
                            ),
                          ),
                          SizedBox(width: 8),
                          PlatformSwitch(
                            value: _rememberPassword,
                            activeColor: Theme.of(context).colorScheme.primary,
                            onChanged: (value) {
                              VibrationUtils.vibrateWithClickIfPossible();
                              setState(() {
                                _rememberPassword = value;
                              });
                            },
                          ),
                        ],
                      ),
                    ),

                  Center(
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        vertical: 24.0,
                        horizontal: 4.0,
                      ),
                      width: double.infinity,
                      child: Column(
                        children: [
                          if (!_browserVerificationRequired)
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: double.infinity,
                              minHeight: 52,
                            ),
                            child: PlatformElevatedButton(
                              color: Theme.of(context).colorScheme.primary,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _loginState == LoginResultStatus.idle
                                      ? Icon(
                                          AppPlatformIcons(context)
                                              .loginUserSolid,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onPrimary,
                                        )
                                      : PlatformCircularProgressIndicator(
                                          material: (context, platform) =>
                                              MaterialProgressIndicatorData(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onPrimary,
                                              ),
                                          cupertino: (context, platform) =>
                                              CupertinoProgressIndicatorData(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onPrimary,
                                              ),
                                        ),
                                  SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      S.of(context).loginTitle,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              onPressed: _loginState == LoginResultStatus.idle
                                  ? () {
                                      VibrationUtils.vibrateWithClickIfPossible();
                                      _verifyAccountAndPassword();
                                    }
                                  : null,
                            ),
                          ),
                          if (!_browserVerificationRequired) SizedBox(height: 24),
                          ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: double.infinity,
                              minHeight: 52,
                            ),
                            child: PlatformElevatedButton(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primaryContainer,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _loginState == LoginResultStatus.idle
                                      ? Icon(
                                          AppPlatformIcons(context)
                                              .loginUserInWebSolid,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onPrimaryContainer,
                                        )
                                      : PlatformCircularProgressIndicator(
                                          material: (context, platform) =>
                                              MaterialProgressIndicatorData(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onPrimaryContainer,
                                              ),
                                          cupertino: (context, platform) =>
                                              CupertinoProgressIndicatorData(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onPrimaryContainer,
                                              ),
                                        ),
                                  SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      S.of(context).signInViaBrowser,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color:
                                            _loginState ==
                                                LoginResultStatus.idle
                                            ? Theme.of(context)
                                                  .colorScheme
                                                  .onPrimaryContainer
                                            : Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              onPressed: _loginState == LoginResultStatus.idle
                                  ? () {
                                      VibrationUtils.vibrateWithClickIfPossible();
                                      Navigator.push(
                                        context,
                                        platformPageRoute(
                                          iosTitle: S
                                              .of(context)
                                              .signInViaBrowser,
                                          context: context,
                                          builder: (context) =>
                                              LoginByWebviewPage(discuz),
                                        ),
                                      );
                                    }
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (accountName == null &&
                      RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(discuz.regname.trim()))
                    Center(
                      child: PlatformTextButton(
                        onPressed: _loginState == LoginResultStatus.idle
                            ? () => Navigator.push(
                                context,
                                platformPageRoute(
                                  context: context,
                                  builder: (_) => LoginByWebviewPage(
                                    discuz, register: true,
                                  ),
                                ),
                              )
                            : null,
                        child: Text(S.of(context).forumRegisterViaBrowser),
                      ),
                    ),
                  if (canAuthenticate)
                    Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: 32.0,
                          horizontal: 8.0,
                        ),
                        child: InkWell(
                          child: Icon(
                            AppPlatformIcons(context).authenticationSecureSolid,
                            semanticLabel: S.of(context).autofillDialogTitle,
                            size: 36,
                          ),
                          onTap: () async {
                            VibrationUtils.vibrateWithClickIfPossible();
                            await _authWithSystemAndAutoFill();
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showAuthenticationDialog() async {
    showPlatformModalSheet(
        context: context,
        builder: (context) => Container(
              color: usesLiquidGlass(context)
                  ? Colors.transparent
                  : Theme.of(context).colorScheme.surface,
              padding: EdgeInsets.symmetric(vertical: 32, horizontal: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(
                      AppPlatformIcons(context).authenticationSecureSolid,
                      color: Theme.of(context).brightness == Brightness.light
                          ? Colors.green.shade700
                          : Colors.green.shade300,
                      size: 48,
                    ),
                  ),
                  Text(S.of(context).authenticationSecurityTitle,
                      style: TextStyle(
                        color: Theme.of(context).textTheme.titleMedium?.color,
                        fontWeight: FontWeight.bold,
                        fontSize: 24,
                      )),
                  SizedBox(
                    height: 16,
                  ),
                  Text(
                      Platform.isIOS
                          ? S.of(context).authenticationSecurityIosContent
                          : S.of(context).authenticationSecurityAndroidContent,
                      style: TextStyle(
                          color:
                              Theme.of(context).textTheme.displayLarge?.color,
                          fontWeight: FontWeight.normal)),
                ],
              ),
            ));
  }
}
