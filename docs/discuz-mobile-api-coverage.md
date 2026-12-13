# Discuz 移动接口适配范围

对照 [Discuz! X3.5 内置掌上论坛](https://gitee.com/Discuz/DiscuzX/tree/v3.5/upload/source/plugin/mobile)（`ccf5574`）和 [Comsenz Discuz-Api 的 v5 扩展](https://github.com/Comsenz/Discuz-Api/tree/e768274/mobile/api/5)（`e768274`）。同一版本的论坛可能安装不同的插件，站点权限、插件配置和当前账号共同决定可用功能。

## 如何判断接口版本

从「论坛导读 → 站点信息」查看论坛版本、API 版本、插件版本、字符集及站点提供的统计。打开此页会重新请求 `check`，仅在站点明确返回有效版本时更新当前论坛保存的 API 版本。缺少的统计不显示，明确返回的零保留。v4 可手动写入临时测试 Cookie 并核对回传值。

客户端的基础接口仍请求 v4。帖子详情、楼层定位和提交前的帖子核对请求 `viewthread` v5，普通回帖和引用回复请求 `sendreply` v5。两个上游的 `mobile.php` 都会把请求版本限制在已安装的最高版本，并向下寻找模块。这样可以避免 v5 插件在读取帖子或检查回复长度时调用缺失的 v4 `discuzcode.htm` 模板。自定义分发器如果拒绝较高版本，需要单独验证。回帖只提交一次。

## 入口和模块

| 功能 | 移动接口 | 适用条件与处理 |
| --- | --- | --- |
| 添加站点、登录和验证 | `check`、`checkcookie`、`login`、`secure`、`seccode` | 可读取数字或字符串字段。登录、发帖和回复处理安全问答、图片验证码及组合验证。 |
| 首页、版块和子版块 | `forumindex`、`forumnav`、`forumdisplay`、`sublist`、`hotforum` | 版块菜单可打开子版块。缺少 `sublist` 模块时改读版块详情。 |
| 导读和主题列表 | `extends`、`hotthread`、`newthreads`、`toplist`、`wsqindex`、v5 `forumguide` | 按扩展清单显示最新主题、回复、精华和图片帖。v5 补充热门、等待回复及缺少的栏目。微社区需要有效的默认版块。 |
| 群组 | v5 `group`、`forum`、`threadclass` | 群组搜索支持空关键词浏览目录。详情页可查看加入条件及浏览范围，只有可读群组才请求分类，仅显示该群组启用的分类。加入和管理仍核对网页表单。 |
| 搜索论坛 | v5 `search` | 全站搜索可主动选择「使用论坛接口搜索」。先读取搜索表单核对权限和验证要求。此版本忽略版块筛选且不返回可复用的搜索 ID，指定版块时走网页，接口翻页提示可能再次消耗积分。 |
| 文章评论 | v5 `portalcomment` | 兼容顶层 `commentlist`，核对文章 ID 和类型，缺少模块或首屏列表为 null 时读取网页。 |
| 发帖、回复与附件 | `viewthread`、`checkpost`、`newthread`、`sendreply`、`smiley`、`forumupload` | 按当前帖子或版块提交，安全问答用表单字段 `secqaahash` 和 `secanswer`。图片按站点给出的地址加载。 |
| 点评、推荐与点赞 | `viewcomment`、`showactivity`、`threadrecommend`、`recommend`、`forummisc`、v5 `support` | 旧点评缺少 ID 时禁用删除。旧推荐和 v5 回复点赞只用于正向操作。 |
| 投票、悬赏、付费和管理 | `pollvote`、`forummisc`、`bestanswer`、`buythread`、`buyattachment`、`topicadmin` | v5 通过 `action=viewvote` 读取允许查看的投票人。隐藏名单或权限错误不会触发重试。购买、采纳和管理保留原有确认流程。 |
| 举报 | v5 `report`、X3.5 同站举报表单 | 提交前核对账号、主题、楼层、版块及表单令牌。只接受明确成功码或对应的网页成功提示。 |
| 收藏 | `myfavforum`、`myfavthread`、`favforum`、`favthread`、v5 `favorite` | 删除前检查完整收藏清单和归属。v5 按原始对象 ID 取消，早期接口按收藏 ID 取消。 |
| 用户与积分 | `profile`、`profiles`、`friend`、`mythread`、`uploadavatar`、`credit`、`mobilesign` | 移动签到使用独立请求，核对账号与结果后记录当日状态。 |
| 私信和提醒 | `checknewpm`、`mypm`、`sendpm`、`publicpm`、`mynotelist` | 刷新私信时尝试更新 UCenter 标记。允许空响应，以后续私信列表为准。 |

## 站内回复提醒

- 普通回帖由主题的提醒开关决定。新主题默认提交 `allownoticeauthor=1`，在「更多发帖选项」关闭「接收回帖通知」时提交 `0`。已发布的主题保留原设置，楼主可在主题菜单选择「开启论坛回复提醒」。开启后只影响后续回帖。
- 普通回帖时，若能核对首帖、楼主和已开启的主题提醒开关，客户端用首帖的 `reppost` 取得论坛签发的 `noticeauthor`，不附带引用正文。没有加载首帖或站点不提供该标记时，由论坛按主题设置处理。回复具体楼层时只指定该楼层，不再另外通知楼主。
- 引用楼层时，客户端用当前会话读取同站 `forum.php?mod=post&action=reply` 引用表单，核对版块、主题、楼层和 `formhash`，再把论坛签发的 `noticeauthor` 随回复正文提交。只传 `repquote`、`reppid` 和 `noticetrimstr` 无法指定提醒接收人。站点未提供该字段时仍可提交引用，提醒取决于站点实现。
- 「通知 → 回复」请求 `mynotelist&view=mypost&type=post`。X3.5 用 `from_idtype=post` 表示普通回帖提醒，`quote` 表示引用提醒。两者都可通过 `notevar.tid` 和 `notevar.pid` 定位新回复。个人屏蔽、匿名回复、待审核和回复自己等情况可能没有提醒。
- 在隔离的 X3.5 内置 v4 和叠加 v5 插件环境中，分别用楼主、楼层作者和引用者三个账号验证普通回帖、引用、关闭提醒及重新开启后的收件人和楼层。

## 手机系统通知

- 楼主先确认自己的主题已开启「论坛回复提醒」。未开启时，主题页会显示「开启论坛回复提醒」。回帖人无法替楼主打开这个开关。
- 登录收件账号，在「设置 → 通知推送服务」开启「开启推送通知服务」，允许系统通知，再为该账号打开「本机检查回复与互动」。首次成功检查只记录当前状态。多账号需要分别开启，登录失效后需重新登录。
- 普通论坛无需安装插件。前台每分钟检查一次，后台向系统申请每 15 分钟检查一次。实际执行时间受系统调度、网络和省电设置影响，尤其在 iOS 上可能长时间不执行。关闭应用后无法保证即时送达。
- 检查时只读当前账号的登录状态，核对 `member_uid`，比较 `notice.newmypost` 和 `mythread` 第一页中自己主题的回帖数。后台不请求会清除未读状态的 `mynotelist`。导读关闭且接口不可用时，改用 `profile` 及同站「我的主题」页面，并核对表单校验值。
- X3.5 会合并同一主题的连续回帖。未读数保持不变时，最近主题的回帖数仍可帮助发现新回复。只识别出一个主题时点通知进入该主题，否则进入通知列表。仅有未读数时也可能包含提及、点评等互动。首页之外的合并回帖可能漏报。
- 论坛已部署 dhpush 并配置推送服务时，可选择「注册论坛实时推送」。注册会向当前论坛提交设备令牌、设备型号和应用标识。普通论坛只需开启本机检查。两种方式都开启时可能重复提醒。
- 在隔离的 X3.5 测试站上，用两个账号依次给第三个账号的主题直接回帖，验证导读开启和关闭时均能识别两次回复，打开站内通知前仍为未读。Android 模拟器手动提前触发后台任务，验证系统通知和点击返回的主题 ID。另用应用正常入口网页登录测试站，开启本机检查并切回前台，收到普通回帖通知后点击进入对应主题，看到最新楼层。自动化回归可运行 `flutter test test/reply_monitor_test.dart`。

## 边界与验证

- 新增写操作只在服务端明确返回 `module_not_exists` 时尝试等价的旧接口。超时、权限拒绝、登录页、无法识别的响应均不会自动重复提交。
- 注册、第三方登录、站点插件、群组成员扩展资料和依赖后台设置的操作保留原站流程。微信、小程序和 OAuth 需要对应的服务配置。上游模块白名单中出现的名称不保证存在可用实现，例如本次核对的 v5 包没有 `activityapplies.php`。
- 隔离联调使用 X3.5 内置 v4 和叠加 v5 的测试站。两者均验证了帖子详情。v4 还核对了站点信息、Cookie、导读、子版块和举报。v5 核对了导读、群组、搜索、文章评论、投票名单，以及测试账号的举报、回复点赞和收藏增删。未向公共论坛提交写操作。
- 本次 v5 包在 PHP 8.4 环境下存在兼容问题，联调使用 PHP 7.4。X3.5 缺少该包群组关键词查询使用的 `fetch_all_search_group`，客户端识别这一具体错误后改用同站群组搜索表单。其他服务端错误按原错误处理。
- 回归测试可运行 `flutter test test/mobile_api_compatibility_test.dart test/forum_guide_test.dart test/reply_captcha_test.dart`。更多交互细节见[掌上论坛功能接入](discuz-mobile-interactions.md)。
