import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:tsumugi/core/text/app_text.dart';
import 'package:tsumugi/l10n/app_text_l10n.dart';
import 'package:tsumugi/l10n/generated/app_localizations.dart';
import 'package:tsumugi/l10n/l10n.dart';
import 'package:tsumugi/shared/appearance/app_locale.dart';
import 'package:tsumugi/shared/appearance/appearance_preferences.dart';

Map<String, String> _texts(String name) => {
  for (final MapEntry(:key, :value) in (jsonDecode(
    File('lib/l10n/app_$name.arb').readAsStringSync(),
  ) as Map).cast<String, Object?>().entries)
    if (!key.startsWith('@')) key: value! as String,
};

final _placeholder = RegExp(r'\{(\w+)(?=[,}])');
final _cjk = RegExp('[\u3000-\u303f\u3400-\u9fff\uff00-\uffef]');

void main() {
  final hans = _texts('zh');
  final hant = _texts('zh_Hant');
  final en = _texts('en');

  test('三种语言的键一致，没有漏译', () {
    expect(hant.keys.toSet(), hans.keys.toSet());
    expect(en.keys.toSet(), hans.keys.toSet());
    for (final MapEntry(:key, :value) in hans.entries) {
      for (final other in [hant[key]!, en[key]!]) {
        expect(other.trim().isEmpty, value.trim().isEmpty, reason: key);
      }
    }
  });

  test('占位符一致', () {
    Set<String> names(String text) => {
      for (final match in _placeholder.allMatches(text)) match[1]!,
    };
    for (final MapEntry(:key, :value) in hans.entries) {
      // 英文不分「集 / 章 / 话」时可以不用 kind，其余参数都要出现。
      expect(names(hant[key]!), names(value), reason: key);
      expect(
        names(en[key]!)..remove('kind'),
        names(value)..remove('kind'),
        reason: key,
      );
    }
  });

  test('英文里没有中文，繁体里没有简体字', () {
    // 只在简体里出现的常用字；繁体文字里出现说明漏译。
    const simplifiedOnly =
        '个为这从会们体关写冲决况净减凑动务励劳势区医单卖卫压厅历县参双发变叠号后听启员响问团园围国图圆圣场坏块坚坛垫处备复够头夹夺奖妈娱学宁实宠审对导寻将尔尘尝层属岁岂岛币带帮广庆库应废开异弃张弹强归当录彻径态怀总恶悬惊惯战戏户执扩扫扬扰报拟拥择担拦挡挥损换据摄数断无旧时显晓暂术机杂权条来极构标树样桥检楼欢残毁毕汇沟没浏涨测浓润渐湿满滤灭灯灵点炼烂热爱爷状独猎环现珐电画畅疗盖盘监盗矿码础确离种积称稳穷窃竖笔签简类纠红级纪纯纳纵纷纸纹线练组细织终绍经结绕绘给络绝统继绩绪续维综缓编缩网罗罚联聪胜脑脚脱艺节苏范荐药获虑虚虽补装见观规视览觉触誉计订认讨让训议记讲许论设访证评识诉词译试话询该详语误说请诸读课谁调谈谢负财责败账货质购贴费资赏赖赢赶趋跃踪车轨转轮软轴载较辅辆辑输辞边达迁过运还进远连迟适选递逻遗释里鉴针钟钥钮钱铁铃错锁键镜长门闭间闲闻阅队阳阴阶际陆陈险随隐难静页顶项顺须顾预领频题颜额风飞饰馆驱驻驾验鲜鸡鸣齐龄';
    for (final MapEntry(:key, :value) in en.entries) {
      expect(_cjk.hasMatch(value), isFalse, reason: '$key: $value');
    }
    for (final MapEntry(:key, :value) in hant.entries) {
      final wrong = value
          .split('')
          .where((c) => simplifiedOnly.contains(c))
          .toSet();
      expect(wrong, isEmpty, reason: '$key: $value');
    }
  });

  test('核心层的每个标识都有三种语言的文字', () {
    for (final locale in appLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final id in AppTextId.values) {
        expect(
          l10n.text(AppText(id, const [1, 2, 3, 4, 5])),
          isNotEmpty,
          reason: '$locale ${id.name}',
        );
      }
    }
  });

  test('存进数据库的说明可以还原，换语言后按新语言显示', () {
    const text = AppText(AppTextId.errRepoConnect, [
      'repo.example.com',
      AppText.raw('timeout'),
    ]);
    final restored = AppText.decode(text.encode());
    expect(restored, text);
    final [zh, zhHant, en] = [
      for (final locale in appLocales)
        lookupAppLocalizations(locale).text(restored),
    ];
    expect({zh, zhHant, en}, hasLength(3));
    // 旧版本存下的中文原样显示。
    expect(AppText.decode('无法连接'), const AppText.raw('无法连接'));
  });

  test('跟随系统时取第一个支持的语言，都不支持时为英文', () {
    Locale pick(List<Locale> system) =>
        resolveAppLocale(AppLanguage.system, system);
    const ja = Locale('ja', 'JP');
    Locale script(String script, [String? country]) => Locale.fromSubtags(
      languageCode: 'zh',
      scriptCode: script,
      countryCode: country,
    );
    expect(pick(const [Locale('zh', 'CN')]), localeZhHans);
    expect(pick(const [Locale('zh')]), localeZhHans);
    expect(pick([script('Hans', 'HK')]), localeZhHans);
    for (final region in ['TW', 'HK', 'MO']) {
      expect(pick([Locale('zh', region)]), localeZhHant);
    }
    expect(pick([script('Hant')]), localeZhHant);
    expect(pick([ja, script('Hant', 'TW')]), localeZhHant);
    expect(pick(const [Locale('en', 'GB'), Locale('zh', 'CN')]), localeEn);
    expect(pick(const [ja]), localeEn);
    expect(pick(const []), localeEn);
    expect(resolveAppLocale(AppLanguage.zhHant, const [ja]), localeZhHant);
  });
}
