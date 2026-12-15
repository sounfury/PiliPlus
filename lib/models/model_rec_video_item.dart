import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models/model_video.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/parse_int.dart';

abstract class BaseRcmdVideoItemModel extends BaseVideoItemModel {
  String? goto;
  String? uri;
  String? rcmdReason;

  // app推荐专属
  int? param;
  String? pgcBadge;
}

class RcmdVideoItemModel extends BaseRcmdVideoItemModel {
  RcmdVideoItemModel();

  RcmdVideoItemModel.fromJson(Map<String, dynamic> json) {
    aid = json["id"];
    bvid = json["bvid"];
    cid = json["cid"];
    goto = json["goto"];
    uri = json["uri"];
    cover = json["pic"];
    title = json["title"];
    duration = json["duration"];
    pubdate = json["pubdate"];
    owner = Owner.fromJson(json["owner"]);
    stat = Stat.fromJson(json["stat"]);
    isFollowed = json["is_followed"] == 1;
    // rcmdReason = json["rcmd_reason"] != null
    //     ? RcmdReason.fromJson(json["rcmd_reason"])
    //     : RcmdReason(content: '');
    rcmdReason = json["rcmd_reason"]?['content'];
  }

  // @override
  // String? get desc => null;
}

/// 自托管 OpenBiliClaw AI 推荐条目，继承 [RcmdVideoItemModel] 以复用首页卡片布局与发布时间渲染。
class OpenBiliClawVideoItemModel extends RcmdVideoItemModel {
  final int recommendationId;
  final String itemKey;
  final String expression;
  final String topicLabel;

  OpenBiliClawVideoItemModel._({
    required this.recommendationId,
    required this.itemKey,
    required this.expression,
    required this.topicLabel,
  });

  static OpenBiliClawVideoItemModel? tryFromOpenBiliClawJson(
    Map<String, dynamic> json,
  ) {
    final platform = (json['source_platform'] as String? ?? '')
        .trim()
        .toLowerCase();
    if (platform.isNotEmpty && platform != 'bilibili') {
      return null;
    }

    final rawBvid = (json['bvid'] as String? ?? json['content_id'] as String? ?? '')
        .trim();
    if (rawBvid.isEmpty || !rawBvid.startsWith('BV')) {
      return null;
    }

    int? parsedAid;
    try {
      parsedAid = IdUtils.bv2av(rawBvid);
    } catch (_) {
      parsedAid = null;
    }

    var coverUrl = (json['cover_url'] as String? ?? '').trim();
    if (coverUrl.startsWith('//')) {
      coverUrl = 'https:$coverUrl';
    }

    int? parsedPubdate;
    final publishedAt = (json['published_at'] as String? ?? '').trim();
    if (publishedAt.isNotEmpty) {
      final dt = DateTime.tryParse(publishedAt);
      if (dt != null) {
        parsedPubdate = dt.millisecondsSinceEpoch ~/ 1000;
      }
    }

    final expression = (json['expression'] as String? ?? '').trim();
    final topicLabel = (json['topic_label'] as String? ?? '').trim();
    final recommendationId = safeToInt(json['id']) ?? 0;
    final itemKey = (json['item_key'] as String? ?? 'bilibili:$rawBvid').trim();

    final item = OpenBiliClawVideoItemModel._(
      recommendationId: recommendationId,
      itemKey: itemKey,
      expression: expression,
      topicLabel: topicLabel,
    )
      ..aid = parsedAid
      ..bvid = rawBvid
      ..goto = 'av'
      ..cover = coverUrl.isEmpty ? null : coverUrl
      ..title = (json['title'] as String? ?? '').trim()
      ..duration = safeToInt(json['duration']) ?? -1
      ..pubdate = parsedPubdate
      ..desc = expression.isEmpty ? null : expression
      ..owner = Owner(
        mid: safeToInt(json['up_mid']),
        name: (json['up_name'] as String? ?? '').trim(),
      )
      ..stat = Stat.fromJson(<String, dynamic>{
        'view': safeToInt(json['view_count']),
        'like': safeToInt(json['like_count']),
        'danmaku': safeToInt(json['danmaku_count']),
      })
      ..rcmdReason = topicLabel.isNotEmpty ? topicLabel : 'AI推荐';

    return item;
  }
}

// @HiveType(typeId: 2)
// class RcmdReason {
//   RcmdReason({
//     this.reasonType,
//     this.content,
//   });
// //   int? reasonType;
// //   String? content;
//
//   RcmdReason.fromJson(Map<String, dynamic> json) {
//     reasonType = json["reason_type"];
//     content = json["content"] ?? '';
//   }
// }
