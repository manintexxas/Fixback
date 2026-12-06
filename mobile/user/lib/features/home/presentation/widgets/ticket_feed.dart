
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:fixback_tokens/fixback_tokens.dart';
import 'package:user/core/utils/app_motion.dart';
import 'package:user/features/home/domain/models/home_models.dart';
import 'package:user/features/home/presentation/widgets/ticket_card.dart';

class TicketFeed extends StatelessWidget {
  const TicketFeed({
    required this.tickets,
    required this.onOpen,
    required this.onShare,
    super.key,
  });

  final List<HomeTicket> tickets;
  final ValueChanged<HomeTicket> onOpen;
  final ValueChanged<HomeTicket> onShare;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(
        FixbackSizes.pagePadding,
        0,
        FixbackSizes.pagePadding,
        FixbackSizes.space6,
      ),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final ticket = tickets[index];

            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: FixbackSizes.contentMaxWidth,
                ),
                child: Padding(
                  padding: const EdgeInsets.only(
                    bottom: FixbackSizes.space4,
                  ),
                  child: _StaggeredTicket(
                    key: ValueKey(ticket.id),
                    index: index,
                    child: TicketCard(
                      ticket: ticket,
                      onOpen: () => onOpen(ticket),
                      onShare: () => onShare(ticket),
                    ),
                  ),
                ),
              ),
            );
          },
          childCount: tickets.length,
        ),
      ),
    );
  }
}

class _StaggeredTicket extends StatefulWidget {
  const _StaggeredTicket({
    required this.index,
    required this.child,
    super.key,
  });

  final int index;
  final Widget child;

  @override
  State<_StaggeredTicket> createState() => _StaggeredTicketState();
}

class _StaggeredTicketState extends State<_StaggeredTicket> {
  Timer? _timer;
  bool _visible = false;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (_scheduled) return;
    _scheduled = true;

    final delay = widget.index < 4
        ? AppMotion.cardDelay(context, widget.index)
        : Duration.zero;

    if (delay == Duration.zero) {
      _visible = true;
      return;
    }

    _timer = Timer(delay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.duration(
      context,
      AppMotion.cardEntrance,
    );

    final curve = AppMotion.curve(
      context,
      AppMotion.entrance,
    );

    return IgnorePointer(
      ignoring: !_visible,
      child: ExcludeSemantics(
        excluding: !_visible,
        child: AnimatedOpacity(
          opacity: _visible ? 1 : 0,
          duration: duration,
          curve: curve,
          child: AnimatedSlide(
            offset: _visible ? Offset.zero : const Offset(0, 0.025),
            duration: duration,
            curve: curve,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
