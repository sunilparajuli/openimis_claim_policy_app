/// GraphQL documents for CSU master data.
abstract final class MasterDataQueries {
  /// `masterData` (openimis-be-tools, branch
  /// `feature/mobile-master-data-graphql`) returns the same JSON object as
  /// `MasterData.txt` in `/api/tools/extracts/download_master_data`, without
  /// the ZIP. Servers without it fall back to the ZIP download.
  static const masterData = r'''
query MobileMasterData {
  masterData
}''';
}
