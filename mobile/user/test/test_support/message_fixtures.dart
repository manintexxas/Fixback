import 'package:user/features/message/presentation/pages/message_page.dart';

const List<MessageConversation> messageTestConversations = [
  MessageConversation(
    initials: 'KS',
    name: 'Koordinator Sektor 04',
    timeLabel: '09:30',
    preview: 'Titik koordinat sudah terverifikasi dan siap ditindaklanjuti.',
    unreadCount: 2,
    isUnread: true,
  ),
  MessageConversation(
    initials: 'RK',
    name: 'Roscik Kampus',
    timeLabel: '12:30 AM',
    preview: 'Kamu di mana?',
  ),
  MessageConversation(
    initials: 'GB',
    name: 'Grup Operasional Barat',
    timeLabel: 'Kemarin',
    preview: 'Rekap catatan mingguan telah disimpan.',
    isGroup: true,
  ),
];
