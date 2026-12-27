/// Informasi pemilik kode undangan (`pairCodes/{code}`).
class PairCodeInfo {
  const PairCodeInfo({
    required this.code,
    required this.uid,
    required this.name,
  });

  final String code;
  final String uid;
  final String name;
}
