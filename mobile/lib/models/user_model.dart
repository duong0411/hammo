class UserModel {
  final String id;
  final String name;
  final String email;
  final String phone;
  final String chipId;

  const UserModel({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.chipId,
  });

  factory UserModel.fromJson(Map<String, dynamic> j) => UserModel(
        id: '${j['id'] ?? j['_id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        email: '${j['email'] ?? ''}',
        phone: '${j['phone'] ?? ''}',
        chipId: ('${j['chipId'] ?? ''}'.trim().isNotEmpty)
            ? '${j['chipId']}'.trim()
            : 'hammo',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'phone': phone,
        'chipId': chipId,
      };

  UserModel copyWith({
    String? name,
    String? phone,
    String? chipId,
  }) =>
      UserModel(
        id: id,
        name: name ?? this.name,
        email: email,
        phone: phone ?? this.phone,
        chipId: chipId ?? this.chipId,
      );
}
