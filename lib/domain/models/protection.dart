enum DepositState {
  held,
  applied,
  returned;

  static DepositState fromString(String value) {
    return switch (value) {
      'applied' => DepositState.applied,
      'returned' => DepositState.returned,
      _ => DepositState.held,
    };
  }
}

class SecurityDeposit {
  const SecurityDeposit({
    required this.id,
    required this.fundId,
    required this.shareId,
    required this.memberName,
    required this.amountPaise,
    required this.state,
  });

  final String id;
  final String fundId;
  final String shareId;
  final String memberName;
  final int amountPaise;
  final DepositState state;
}

class InAppAlert {
  const InAppAlert({
    required this.id,
    required this.userId,
    required this.dedupKey,
    required this.title,
    required this.body,
    required this.createdAt,
    this.fundId,
    this.readAt,
  });

  final String id;
  final String? fundId;
  final String userId;
  final String dedupKey;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get isRead => readAt != null;
}
