import 'dart:async';

import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import '../data/experience_snapshot.dart';

/// Compact secondary indicator for the most recently granted EXP reward.
/// The total EXP balance is intentionally never displayed.
class RecentExperienceIndicator extends StatefulWidget {
  const RecentExperienceIndicator({
    required this.reward,
    super.key,
  });

  final RecentExperienceReward reward;

  @override
  State<RecentExperienceIndicator> createState() =>
      _RecentExperienceIndicatorState();
}

class _RecentExperienceIndicatorState
    extends State<RecentExperienceIndicator> {
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _refreshTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void didUpdateWidget(covariant RecentExperienceIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reward.createdAt != widget.reward.createdAt) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = FixbackColors.of(context);
    final label = widget.reward.relativeTimeLabel();

    return Semantics(
      label: 'Received +${widget.reward.rewardExp} EXP $label',
      child: Text(
        '+${widget.reward.rewardExp} EXP · $label',
        key: const ValueKey('profile-recent-exp-indicator'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: colors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
