import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class FinSightAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final Widget? leading;
  final List<Widget>? actions;
  final bool centerTitle;

  const FinSightAppBar({
    super.key,
    required this.title,
    this.leading,
    this.actions,
    this.centerTitle = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = SmsColors.of(context);
    final canPop = Navigator.canPop(context);
    final effectiveLeading =
        leading ??
        (canPop
            ? IconButton(
                icon: Icon(
                  Icons.arrow_back_rounded,
                  color: c.textPrimary,
                ),
                onPressed: () => Navigator.of(context).pop(),
              )
            : null);

    return AppBar(
      title: Text(
        title,
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: c.textPrimary,
          letterSpacing: -0.5,
          fontFamily: 'Inter',
        ),
      ),
      centerTitle: centerTitle,
      backgroundColor: c.background,
      elevation: 0,
      scrolledUnderElevation: 0,
      leading: effectiveLeading,
      actions: actions,
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}
