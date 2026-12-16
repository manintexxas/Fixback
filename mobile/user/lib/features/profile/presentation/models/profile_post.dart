class ProfilePost {
  const ProfilePost({
    required this.title,
    required this.description,
    required this.dateLabel,
    this.locationLabel,
    this.statusLabel,
  });

  final String title;
  final String description;
  final String dateLabel;
  final String? locationLabel;
  final String? statusLabel;
}
