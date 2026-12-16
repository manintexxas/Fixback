import 'package:flutter/material.dart';
import 'package:fixback_tokens/fixback_tokens.dart';

import 'package:user/app/shell/widgets/app_menu_header.dart';

enum _ActivityFilter { all, action, post }

class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key});

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  _ActivityFilter _selectedFilter = _ActivityFilter.all;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);

    return Column(
      children: [
        AppMenuHeader(
          key: const ValueKey('activity-header'),
          showBottomBorder: false,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Activity',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                constraints: const BoxConstraints(
                  minWidth: 34,
                  minHeight: 30,
                ),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(
                  horizontal: FixbackSizes.space2,
                ),
                decoration: BoxDecoration(
                  color: fixback.surfaceContainer,
                  borderRadius: BorderRadius.circular(
                    FixbackSizes.radiusPill,
                  ),
                ),
                child: Text(
                  '—',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: fixback.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            FixbackSizes.pagePadding,
            0,
            FixbackSizes.pagePadding,
            FixbackSizes.space3,
          ),
          child: Row(
            children: [
              _FilterChip(
                label: 'All',
                selected: _selectedFilter == _ActivityFilter.all,
                onTap: () => _selectFilter(_ActivityFilter.all),
              ),
              const SizedBox(width: FixbackSizes.space2),
              _FilterChip(
                label: 'Action',
                selected: _selectedFilter == _ActivityFilter.action,
                onTap: () => _selectFilter(_ActivityFilter.action),
              ),
              const SizedBox(width: FixbackSizes.space2),
              _FilterChip(
                label: 'Post',
                selected: _selectedFilter == _ActivityFilter.post,
                onTap: () => _selectFilter(_ActivityFilter.post),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: fixback.borderSubtle),
        const Expanded(child: _EmptyActivityState()),
      ],
    );
  }

  void _selectFilter(_ActivityFilter filter) {
    if (filter != _selectedFilter) setState(() => _selectedFilter = filter);
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    return Material(
      color: selected
          ? fixback.accentLilac.withValues(alpha: 0.16)
          : theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(
            horizontal: FixbackSizes.space4,
            vertical: FixbackSizes.space2,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FixbackSizes.radiusPill),
            border: Border.all(
              color: selected ? fixback.accentLilac : fixback.borderSubtle,
            ),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: selected
                  ? theme.colorScheme.primary
                  : fixback.textSecondary,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyActivityState extends StatelessWidget {
  const _EmptyActivityState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fixback = FixbackColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(FixbackSizes.space5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.history_rounded,
              size: 38,
              color: fixback.textSecondary.withValues(alpha: 0.72),
            ),
            const SizedBox(height: FixbackSizes.space3),
            Text(
              'Your activity will appear here',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: FixbackSizes.space1),
            Text(
              'There are no activity records available yet.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: fixback.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
