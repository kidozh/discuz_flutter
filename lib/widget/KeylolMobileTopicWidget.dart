import '../utility/forum_feed_filters.dart';

import 'package:discuz_flutter/utility/pane_navigation.dart';

import '../utility/DashboardPreferences.dart';
import '../utility/EasyRefreshUtils.dart';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../JsonResult/DisplayForumResult.dart';
import '../entity/DiscuzError.dart';
import '../provider/DiscuzAndUserNotifier.dart';
import '../screen/EmptyScreen.dart';
import '../utility/KeylolPortalParser.dart';
import '../utility/NetworkUtils.dart';
import 'ErrorCard.dart';
import 'ForumThreadWidget.dart';
import 'KeylolTopicTabs.dart';
import 'LoadingStateWidget.dart';

class KeylolMobileTopicWidget extends StatefulWidget {
  final ThreadSelectionCallback? onSelectTid;

  const KeylolMobileTopicWidget({super.key, this.onSelectTid});

  @override
  State<KeylolMobileTopicWidget> createState() => _KeylolMobileTopicState();
}

class _KeylolMobileTopicState extends State<KeylolMobileTopicWidget> {
  bool _isLoading = true;
  List<KeylolPortalTopic> _topics = [];
  DiscuzError? _error;
  CancelToken? _request;

  @override
  void initState() {
    super.initState();
    _loadTopics();
  }

  Future<void> _loadTopics() async {
    _request?.cancel();
    final request = CancelToken();
    _request = request;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final account = context.read<DiscuzAndUserNotifier>();
    final session = account.sessionIdentity;
    bool isCurrent() =>
        mounted &&
        !request.isCancelled &&
        identical(session, account.sessionIdentity);
    try {
      final user = account.user;
      final dio = await NetworkUtils.getDioWithPersistCookieJar(user);
      if (!isCurrent()) return;
      dio.options.connectTimeout = const Duration(seconds: 20);
      final response = await dio.get<String>(
        'https://keylol.com',
        cancelToken: request,
        options: Options(
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 20),
        ),
      );
      if (!isCurrent()) return;
      final topics = parseKeylolPortalTopics(response.data ?? '');
      setState(() {
        _topics = topics;
        _isLoading = false;
      });
    } catch (error) {
      if (!isCurrent()) return;
      setState(() {
        _isLoading = false;
        _error = EasyRefreshUtils.requestError(context, error);
      });
    }
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = context.watch<DiscuzAndUserNotifier>();
    final discuz = source.discuz;
    if (discuz == null || !DashboardPreferences.isKeylol(discuz.baseURL)) {
      return const SizedBox.shrink();
    }
    if (_isLoading) return const Center(child: LoadingStateWidget());
    if (_error != null) return ErrorCard(_error!, _loadTopics);
    if (_topics.isEmpty) return EmptyScreen();
    return withForumFeedFilters(
      discuz,
      source.user,
      (context, rules) => KeylolTopicTabs(
        titles: _topics.map((topic) => topic.title).toList(),
        topicBuilder: (context, topicIndex) {
          final threads = _topics[topicIndex].threads
              .where(
                (thread) => !hidesForumThread(rules, thread.tid, thread.title),
              )
              .toList();
          return ListView.builder(
            itemCount: threads.length,
            itemBuilder: (context, index) {
              final item = threads[index];
              final threadType = ThreadType()..idNameMap = {'0': item.forum};
              return ForumThreadWidget(
                discuz,
                source.user,
                item.convertToForumThread(),
                threadType,
                widget.onSelectTid,
              );
            },
          );
        },
      ),
    );
  }
}
