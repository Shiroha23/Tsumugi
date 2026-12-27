part of 'adaptive.dart';

/// iOS 的底部表单（docs/design/ios.md §4.7）：左上取消或返回，右上主按钮，
/// 其余操作放在内容下方。
class _CupertinoFormSheet<T> extends StatelessWidget {
  const _CupertinoFormSheet({
    required this.title,
    required this.actions,
    required this.children,
  });

  final Widget title;
  final List<AppDialogAction<T>> actions;
  final List<Widget> children;

  static const _leave = {'取消', '返回', '关闭'};

  @override
  Widget build(BuildContext context) {
    final leave = actions.where((a) => _leave.contains(a.label)).firstOrNull;
    final primary = actions
        .where((a) => a != leave && (a.isDefault || a.isDestructive))
        .firstOrNull;
    final others = actions.where((a) => a != leave && a != primary);
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: SizedBox(
                height: 44,
                child: NavigationToolbar(
                  leading: leave == null
                      ? null
                      : _LeaveButton(
                          label: leave.label,
                          onPressed: leave._activate(context),
                        ),
                  middle: Semantics(
                    header: true,
                    child: DefaultTextStyle.merge(
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        height: 22 / 17,
                        letterSpacing: 0,
                        fontWeight: systemWeight(context, FontWeight.w600),
                        color: AppColors.of(context).text,
                      ),
                      child: title,
                    ),
                  ),
                  trailing: primary == null
                      ? null
                      : _PrimaryButton(
                          label: primary.label,
                          destructive: primary.isDestructive,
                          onPressed: primary._activate(context),
                        ),
                ),
              ),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                (media.viewInsets.bottom > 0 ? 0 : media.padding.bottom) + 24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...children,
                  for (final action in others)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: CupertinoActionButton(
                        label: action.label,
                        onPressed: action._activate(context),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 没有分组的内容放在一张圆角 22 的卡片里，与分组列表一致。
class _FormCard extends StatelessWidget {
  const _FormCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRSuperellipse(
    borderRadius: const BorderRadius.all(Radius.circular(22)),
    child: Material(
      color: c.CupertinoColors.secondarySystemGroupedBackground.resolveFrom(
        context,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DefaultTextStyle.merge(
          style: AppTypography.of(context).body,
          child: child,
        ),
      ),
    ),
  );
}

class _LeaveButton extends StatelessWidget {
  const _LeaveButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => _CupertinoPressable(
    onPressed: onPressed,
    child: Container(
      width: 44,
      height: 44,
      decoration: ShapeDecoration(
        color: c.CupertinoColors.secondarySystemFill.resolveFrom(context),
        shape: const CircleBorder(),
      ),
      child: AppIcon(
        label == '返回' ? Icons.arrow_back_ios_new_rounded : Icons.close_rounded,
        size: 20,
        color: AppColors.of(context).text,
        semanticLabel: label,
      ),
    ),
  );
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.destructive,
    required this.onPressed,
  });

  final String label;
  final bool destructive;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => _CupertinoPressable(
    onPressed: onPressed,
    child: Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: ShapeDecoration(
        color: destructive
            ? AppleColors.red.resolveFrom(context)
            : AppColors.of(context).accent,
        shape: const StadiumBorder(),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            fontSize: 17,
            height: 22 / 17,
            letterSpacing: 0,
            fontWeight: systemWeight(context, FontWeight.w600),
            color: Colors.white,
          ),
        ),
      ),
    ),
  );
}
