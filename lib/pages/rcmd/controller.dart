import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/openbiliclaw.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/pages/common/common_controller.dart'
    show RefreshImplMixin;
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';

class RcmdController extends CommonListController with RefreshImplMixin {
  late bool enableSaveLastData = Pref.enableSaveLastData;

  /// 可在设置页切换后立即生效，无需重启
  RcmdSource rcmdSource = Pref.rcmdSource;

  int? lastRefreshAt;
  late bool savedRcmdTip = Pref.savedRcmdTip;
  bool _isManualRefresh = false;

  @override
  bool get isEnd => false;

  @override
  void onInit() {
    super.onInit();
    page = 0;
    queryData();
  }

  List<String> _currentBvids() {
    if (loadingState.value case Success(:final response)) {
      if (response != null && response.isNotEmpty) {
        return response
            .whereType<BaseSimpleVideoItemModel>()
            .map((e) => e.bvid)
            .whereType<String>()
            .where((b) => b.isNotEmpty)
            .toList();
      }
    }
    return const <String>[];
  }

  @override
  Future<LoadingState> customGetData() {
    final isManualRefresh = _isManualRefresh;
    _isManualRefresh = false;
    return switch (rcmdSource) {
      RcmdSource.app => VideoHttp.rcmdVideoListApp(freshIdx: page),
      // 桌面端：与官方 Windows 客户端一致，每次请求 30 条
      RcmdSource.desktop => VideoHttp.rcmdVideoList(
        freshIdx: page,
        ps: 30,
        desktop: true,
      ),
      RcmdSource.web => VideoHttp.rcmdVideoList(freshIdx: page, ps: 20),
      RcmdSource.openBiliClaw => OpenBiliClawHttp.rcmdVideoList(
        refresh: isManualRefresh && page == 0,
        loadMore: page > 0,
        excludedBvids: _currentBvids(),
      ),
    };
  }

  @override
  bool handleError(String? errMsg) {
    if (rcmdSource == RcmdSource.openBiliClaw) {
      if (loadingState.value is Success) {
        if (errMsg != null && errMsg.isNotEmpty) {
          SmartDialog.showToast(errMsg);
        }
        return enableSaveLastData;
      }
      return false;
    }
    return enableSaveLastData;
  }

  @override
  void handleListResponse(List dataList) {
    if (enableSaveLastData && page == 0) {
      if (loadingState.value case Success(:final response)) {
        if (response != null && response.isNotEmpty) {
          if (savedRcmdTip) {
            lastRefreshAt = dataList.length;
          }
          if (response.length > 200) {
            dataList.addAll(response.take(50));
          } else {
            dataList.addAll(response);
          }
        }
      }
    }
  }

  @override
  Future<void> onRefresh() {
    page = 0;
    isEnd = false;
    _isManualRefresh = true;
    return queryData();
  }

  @override
  Future<void> onReload() {
    loadingState.value = LoadingState<List<dynamic>?>.loading();
    page = 0;
    isEnd = false;
    _isManualRefresh = false;
    return queryData();
  }

  void toTopAndRefresh() {
    scrollController.jumpToTop();
    showRefresh();
  }
}
