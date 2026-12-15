import 'dart:async' show unawaited;

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/utils/global_data.dart';
import 'package:PiliPlus/utils/recommend_filter.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

/// 自托管 OpenBiliClaw 推荐服务客户端。
///
/// 使用独立 [Dio] 实例，避免混入 B 站 Cookie、WBI 签名或风控拦截器。
abstract final class OpenBiliClawHttp {
  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 45),
      sendTimeout: const Duration(seconds: 15),
      validateStatus: (status) => status != null && status < 500,
    ),
  );

  static final Map<String, String> _cookies = <String, String>{};
  static String _cookieBaseUrl = '';
  static int _requestCounter = 0;

  static const int _commentTextMaxChars = 200;
  static final RegExp _controlCharsRe = RegExp(
    r'[\u0000-\u001F\u007F-\u009F\u200B-\u200F\u202A-\u202E\u2060-\u206F\uFEFF]',
  );

  /// 当前是否已配置可用的 OpenBiliClaw 服务地址。
  static bool get isConfigured =>
      normalizeBaseUrl(Pref.openBiliClawUrl).isNotEmpty;

  /// 清空内存中的会话 Cookie（在修改服务地址或密码后调用）。
  static void resetSession() {
    _cookies.clear();
    _cookieBaseUrl = '';
  }

  /// 归一化用户输入的 OpenBiliClaw 服务地址。
  ///
  /// 支持去掉误粘贴的 `/web`、`/m`、`/setup` 后缀与末尾斜杠；
  /// 未填协议时，本机/局域网地址默认 `http://`，公网域名默认 `https://`。
  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      final lower = trimmed.toLowerCase();
      final isLocal =
          lower.startsWith('localhost') ||
          lower.startsWith('127.') ||
          lower.startsWith('10.') ||
          lower.startsWith('192.168.') ||
          lower.startsWith('172.');
      trimmed = '${isLocal ? 'http' : 'https'}://$trimmed';
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return '';
    }
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    for (final suffix in const ['/web', '/m', '/setup']) {
      if (path.endsWith(suffix)) {
        path = path.substring(0, path.length - suffix.length);
        break;
      }
    }
    final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    return '${uri.scheme}://$authority$path';
  }

  static String _originOf(String baseUrl) {
    final uri = Uri.parse(baseUrl);
    final authority = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    return '${uri.scheme}://$authority';
  }

  static String _cookieHeaderFor(String baseUrl) {
    if (_cookieBaseUrl != baseUrl || _cookies.isEmpty) {
      return '';
    }
    return _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  static void _storeSetCookies(String baseUrl, Headers headers) {
    final setCookies = headers['set-cookie'];
    if (setCookies == null || setCookies.isEmpty) {
      return;
    }
    if (_cookieBaseUrl != baseUrl) {
      _cookies.clear();
      _cookieBaseUrl = baseUrl;
    }
    for (final raw in setCookies) {
      final firstPart = raw.split(';').first.trim();
      final eqIndex = firstPart.indexOf('=');
      if (eqIndex > 0) {
        final name = firstPart.substring(0, eqIndex).trim();
        final value = firstPart.substring(eqIndex + 1).trim();
        if (name.isNotEmpty) {
          _cookies[name] = value;
        }
      }
    }
  }

  static Map<String, String> _headers(String baseUrl) {
    final cookie = _cookieHeaderFor(baseUrl);
    return <String, String>{
      'Content-Type': 'application/json',
      'Origin': _originOf(baseUrl),
      'X-OBC-Auth': '1',
      if (cookie.isNotEmpty) 'Cookie': cookie,
    };
  }

  static String _nextRequestId(String prefix) {
    _requestCounter++;
    return '$prefix-${DateTime.now().millisecondsSinceEpoch}-$_requestCounter';
  }

  static Future<String?> _login(String baseUrl, String password) async {
    if (password.isEmpty) {
      return 'OpenBiliClaw 需要密码认证，请先在推荐设置中填写密码';
    }
    try {
      final res = await _dio.post<dynamic>(
        '$baseUrl/api/auth/login',
        data: <String, dynamic>{'password': password},
        options: Options(headers: _headers(baseUrl)),
      );
      _storeSetCookies(baseUrl, res.headers);
      final status = res.statusCode ?? 0;
      if (status == 200 && res.data is Map && res.data['ok'] == true) {
        return null;
      }
      if (status == 401 || status == 403) {
        return 'OpenBiliClaw 密码错误（HTTP $status）';
      }
      return 'OpenBiliClaw 登录失败（HTTP $status）';
    } on DioException catch (e) {
      return _formatDioError(e);
    } catch (e) {
      return 'OpenBiliClaw 登录异常：$e';
    }
  }

  static Future<({Response<dynamic>? response, String? error})> _sendRequest({
    required String baseUrl,
    required String password,
    required String method,
    required String path,
    Map<String, dynamic>? data,
  }) async {
    if (_cookieBaseUrl != baseUrl) {
      resetSession();
    }
    if (_cookieHeaderFor(baseUrl).isEmpty && password.isNotEmpty) {
      final loginErr = await _login(baseUrl, password);
      if (loginErr != null) {
        return (response: null, error: loginErr);
      }
    }

    Future<Response<dynamic>> execute() {
      return _dio.request<dynamic>(
        '$baseUrl$path',
        data: data,
        options: Options(
          method: method,
          headers: _headers(baseUrl),
        ),
      );
    }

    try {
      var res = await execute();
      _storeSetCookies(baseUrl, res.headers);
      if (res.statusCode == 401 || res.statusCode == 403) {
        resetSession();
        final loginErr = await _login(baseUrl, password);
        if (loginErr != null) {
          return (response: null, error: loginErr);
        }
        res = await execute();
        _storeSetCookies(baseUrl, res.headers);
      }
      return (response: res, error: null);
    } on DioException catch (e) {
      return (response: null, error: _formatDioError(e));
    } catch (e) {
      return (response: null, error: '请求 OpenBiliClaw 失败：$e');
    }
  }

  static String _formatDioError(DioException e) {
    return switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => '连接 OpenBiliClaw 超时，请检查网络与地址',
      DioExceptionType.connectionError => '无法连接到 OpenBiliClaw，请检查服务是否在线',
      DioExceptionType.badCertificate => 'OpenBiliClaw HTTPS 证书校验失败',
      _ => e.message ?? '请求 OpenBiliClaw 失败',
    };
  }

  /// 测试与 OpenBiliClaw 服务的连接及登录状态。
  static Future<LoadingState<String>> testConnection({
    required String rawUrl,
    required String password,
  }) async {
    final baseUrl = normalizeBaseUrl(rawUrl);
    if (baseUrl.isEmpty) {
      return const Error('服务地址格式无效，请填写如 https://example.com');
    }
    resetSession();
    final result = await _sendRequest(
      baseUrl: baseUrl,
      password: password,
      method: 'GET',
      path: '/api/health',
    );
    if (result.error != null) {
      return Error(result.error);
    }
    final res = result.response!;
    if (res.statusCode != 200) {
      return Error('连接失败（HTTP ${res.statusCode}）');
    }
    final recResult = await _sendRequest(
      baseUrl: baseUrl,
      password: password,
      method: 'GET',
      path: '/api/recommendations',
    );
    if (recResult.error != null) {
      return Error(recResult.error);
    }
    final recRes = recResult.response!;
    if (recRes.statusCode != 200) {
      return Error('读取推荐接口失败（HTTP ${recRes.statusCode}）');
    }
    final items = recRes.data is Map ? recRes.data['items'] : null;
    final count = items is List ? items.length : 0;
    return Success('连接成功，当前可用推荐 $count 条');
  }

  /// 拉取 OpenBiliClaw 首页推荐列表。
  ///
  /// - [refresh] 为 true（下拉刷新）时走 `/api/recommendations/reshuffle`，
  ///   若返回空则回落到 `GET /api/recommendations`；
  /// - [loadMore] 为 true（上拉加载更多）时走 `/api/recommendations/append`；
  /// - 首次进入走 `GET /api/recommendations`。
  static Future<LoadingState<List<OpenBiliClawVideoItemModel>>> rcmdVideoList({
    required bool refresh,
    required bool loadMore,
    List<String> excludedBvids = const <String>[],
  }) async {
    final baseUrl = normalizeBaseUrl(Pref.openBiliClawUrl);
    if (baseUrl.isEmpty) {
      return const Error('请先在「推荐设置 → OpenBiliClaw 配置」填写服务地址');
    }
    final password = Pref.openBiliClawPassword;

    Future<({Response<dynamic>? response, String? error})> fetchJson() async {
      if (loadMore) {
        return _sendRequest(
          baseUrl: baseUrl,
          password: password,
          method: 'POST',
          path: '/api/recommendations/append',
          data: <String, dynamic>{
            'excluded_bvids': excludedBvids,
            'source_platform': 'bilibili',
            'request_id': _nextRequestId('piliplus-append'),
          },
        );
      }
      if (refresh) {
        final reshuffle = await _sendRequest(
          baseUrl: baseUrl,
          password: password,
          method: 'POST',
          path: '/api/recommendations/reshuffle',
          data: <String, dynamic>{
            'excluded_bvids': excludedBvids,
            'source_platform': 'bilibili',
            'request_id': _nextRequestId('piliplus-reshuffle'),
          },
        );
        if (reshuffle.error == null &&
            reshuffle.response?.statusCode == 200 &&
            reshuffle.response?.data is Map &&
            reshuffle.response!.data['items'] is List &&
            (reshuffle.response!.data['items'] as List).isNotEmpty) {
          return reshuffle;
        }
      }
      return _sendRequest(
        baseUrl: baseUrl,
        password: password,
        method: 'GET',
        path: '/api/recommendations',
      );
    }

    final result = await fetchJson();
    if (result.error != null) {
      return Error(result.error);
    }
    final res = result.response!;
    if (res.statusCode != 200 || res.data is! Map) {
      return Error('OpenBiliClaw 返回异常（HTTP ${res.statusCode}）');
    }

    final rawItems = res.data['items'];
    if (rawItems is! List) {
      return const Success(<OpenBiliClawVideoItemModel>[]);
    }

    final blackMids = GlobalData().blackMids;
    final seen = <String>{};
    final list = <OpenBiliClawVideoItemModel>[];
    for (final raw in rawItems) {
      if (raw is! Map) {
        continue;
      }
      final item = OpenBiliClawVideoItemModel.tryFromOpenBiliClawJson(
        Map<String, dynamic>.from(raw),
      );
      if (item == null) {
        continue;
      }
      final bvid = item.bvid;
      if (bvid == null || !seen.add(bvid)) {
        continue;
      }
      if (item.owner.mid != null && blackMids.contains(item.owner.mid)) {
        continue;
      }
      if (!RecommendFilter.filterWithExempt(item)) {
        list.add(item);
      }
    }
    return Success(list);
  }

  /// 将「喜欢 / 不感兴趣 / 备注」反馈回传给 OpenBiliClaw。
  static Future<LoadingState<void>> submitFeedback({
    required OpenBiliClawVideoItemModel item,
    required String feedbackType,
    String note = '',
  }) async {
    final baseUrl = normalizeBaseUrl(Pref.openBiliClawUrl);
    if (baseUrl.isEmpty) {
      return const Error('未配置 OpenBiliClaw 服务地址');
    }
    final result = await _sendRequest(
      baseUrl: baseUrl,
      password: Pref.openBiliClawPassword,
      method: 'POST',
      path: '/api/feedback',
      data: <String, dynamic>{
        'recommendation_id': item.recommendationId,
        'feedback_type': feedbackType,
        'note': note,
        'request_id': _nextRequestId('piliplus-fb'),
        'bvid': item.bvid ?? '',
        'item_key': item.itemKey,
      },
    );
    if (result.error != null) {
      return Error(result.error);
    }
    final res = result.response!;
    if (res.statusCode == 200 && res.data is Map && res.data['ok'] == true) {
      return const Success(null);
    }
    final detail = res.data is Map ? res.data['detail']?.toString() : null;
    return Error(detail ?? '反馈提交失败（HTTP ${res.statusCode}）');
  }

  /// 构造规范的 B 站视频 URL，确保 OpenBiliClaw 去重键与撤销匹配一致。
  static String buildVideoUrl({String? bvid, int? epId}) {
    final cleanBvid = (bvid ?? '').trim();
    if (cleanBvid.isNotEmpty) {
      return 'https://www.bilibili.com/video/$cleanBvid';
    }
    if (epId != null && epId > 0) {
      return 'https://www.bilibili.com/bangumi/play/ep$epId';
    }
    return '';
  }

  /// 清理评论/弹幕正文中的控制字符并截断至 OpenBiliClaw 上限（200 字）。
  static String sanitizeCommentText(String raw) {
    final cleaned = raw.replaceAll(_controlCharsRe, ' ').trim();
    if (cleaned.length <= _commentTextMaxChars) {
      return cleaned;
    }
    return cleaned.substring(0, _commentTextMaxChars);
  }

  /// 构造符合 OpenBiliClaw `POST /api/events` 协议的单条行为事件。
  static Map<String, dynamic>? buildBehaviorEvent({
    required String type,
    String? bvid,
    int? epId,
    String? url,
    String? title,
    String? author,
    int? timestampMs,
    Map<String, dynamic>? extraMetadata,
  }) {
    final cleanType = type.trim();
    if (cleanType.isEmpty) {
      return null;
    }
    final cleanBvid = (bvid ?? '').trim();
    final canonicalUrl = (url ?? '').trim().isNotEmpty
        ? url!.trim()
        : buildVideoUrl(bvid: cleanBvid, epId: epId);
    if (canonicalUrl.isEmpty) {
      return null;
    }
    final cleanTitle = (title ?? '').trim();
    final cleanAuthor = (author ?? '').trim();
    final ts = timestampMs ?? DateTime.now().millisecondsSinceEpoch;
    final metadata = <String, dynamic>{
      'source': 'piliplus',
      if (cleanBvid.isNotEmpty) 'bvid': cleanBvid,
      if (epId != null && epId > 0) 'ep_id': epId,
      if (cleanAuthor.isNotEmpty) ...<String, dynamic>{
        'author': cleanAuthor,
        'up_name': cleanAuthor,
      },
      if (extraMetadata != null) ...extraMetadata,
    };
    if (metadata['comment_text'] is String) {
      final sanitized = sanitizeCommentText(metadata['comment_text'] as String);
      if (sanitized.isEmpty) {
        metadata.remove('comment_text');
      } else {
        metadata['comment_text'] = sanitized;
      }
    }
    return <String, dynamic>{
      'type': cleanType,
      'url': canonicalUrl,
      'title': cleanTitle,
      'timestamp': ts,
      'source_platform': 'bilibili',
      'context': <String, dynamic>{},
      'metadata': metadata,
      'event_id': _nextRequestId('piliplus-$cleanType'),
    };
  }

  /// 构造撤销事件（如取消点赞、取消收藏），用于折减 OpenBiliClaw 中早前的正向信号。
  static Map<String, dynamic>? buildRetractionEvent({
    required String retractedAction,
    String? bvid,
    int? epId,
    String? url,
    String? title,
    String? author,
    int? timestampMs,
  }) {
    final cleanAction = retractedAction.trim().toLowerCase();
    if (cleanAction.isEmpty) {
      return null;
    }
    return buildBehaviorEvent(
      type: 'feedback',
      bvid: bvid,
      epId: epId,
      url: url,
      title: title,
      author: author,
      timestampMs: timestampMs,
      extraMetadata: <String, dynamic>{
        'feedback_type': 'retraction',
        'retracted_action': cleanAction,
        'signal_strength': 0.2,
      },
    );
  }

  /// 将一批用户互动行为静默上报至 OpenBiliClaw `POST /api/events`。
  ///
  /// 未配置服务地址或网络不可用时静默跳过，不影响 PiliPlus 原交互。
  static Future<bool> reportEvents(List<Map<String, dynamic>> events) async {
    if (events.isEmpty) {
      return false;
    }
    final baseUrl = normalizeBaseUrl(Pref.openBiliClawUrl);
    if (baseUrl.isEmpty) {
      return false;
    }
    try {
      final result = await _sendRequest(
        baseUrl: baseUrl,
        password: Pref.openBiliClawPassword,
        method: 'POST',
        path: '/api/events',
        data: <String, dynamic>{'events': events},
      );
      if (result.error != null) {
        if (kDebugMode) {
          debugPrint('OpenBiliClaw reportEvents error: ${result.error}');
        }
        return false;
      }
      final status = result.response?.statusCode ?? 0;
      return status == 200;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('OpenBiliClaw reportEvents exception: $e');
      }
      return false;
    }
  }

  /// 异步触发一批行为上报（fire-and-forget）。
  static void reportEventsAsync(List<Map<String, dynamic>?> events) {
    if (!isConfigured) {
      return;
    }
    final valid = <Map<String, dynamic>>[
      for (final e in events)
        if (e != null) e,
    ];
    if (valid.isEmpty) {
      return;
    }
    unawaited(reportEvents(valid));
  }
}
