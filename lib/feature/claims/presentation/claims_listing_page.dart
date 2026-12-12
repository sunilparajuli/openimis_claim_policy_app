import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/config/currency_provider.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/feature/claims/data/offline/claim_sqlite_database.dart';
import 'package:openimis_claim_policy_app/feature/claims/presentation/claim_search_page.dart';
import 'package:openimis_claim_policy_app/feature/claims/presentation/claim_wizard_page.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/offline_claim_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/utils/styles/app_color.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// Tabs of the APK `ClaimListingActivity`, read from the local claims store.
enum ClaimStatusTab {
  entered('Entered / Pending', Colors.orange, ClaimListTab.entered),
  accepted('Accepted', CustomColors.SuccessGreen, ClaimListTab.accepted),
  rejected('Rejected', CustomColors.NavRed, ClaimListTab.rejected);

  final String label;
  final Color color;
  final ClaimListTab listTab;
  const ClaimStatusTab(this.label, this.color, this.listTab);
}

class ClaimsListingPage extends ConsumerStatefulWidget {
  const ClaimsListingPage({super.key});

  @override
  ConsumerState<ClaimsListingPage> createState() => _ClaimsListingPageState();
}

class _ClaimsListingPageState extends ConsumerState<ClaimsListingPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _searchController = TextEditingController();
  bool _isLoading = true;
  String _searchQuery = '';
  Map<ClaimStatusTab, List<OfflineClaimRecord>> _claims = const {};

  MoneyFormatter get _money => ref.read(moneyFormatterProvider);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: ClaimStatusTab.values.length,
      vsync: this,
    );
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final repository = ref.read(offlineClaimRepositoryProvider);
    final result = <ClaimStatusTab, List<OfflineClaimRecord>>{};
    for (final tab in ClaimStatusTab.values) {
      result[tab] = await repository.getClaimsForTab(tab.listTab);
    }
    if (!mounted) return;
    setState(() {
      _claims = result;
      _isLoading = false;
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<OfflineClaimRecord> _filtered(ClaimStatusTab tab) {
    final claims = _claims[tab] ?? const [];
    if (_searchQuery.isEmpty) return claims;
    final query = _searchQuery.toLowerCase();
    return claims
        .where(
          (claim) =>
              claim.claimCode.toLowerCase().contains(query) ||
              claim.insureeChfId.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  Future<void> _open(OfflineClaimRecord claim, ClaimStatusTab tab) async {
    await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ClaimWizardPage(
          claimUuid: claim.claimUuid,
          readOnly: tab != ClaimStatusTab.entered,
        ),
      ),
    );
    if (mounted) await _loadData();
  }

  Future<void> _openNew() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ClaimWizardPage()),
    );
    if (mounted) await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(moneyFormatterProvider);
    return Scaffold(
      appBar: AppAppBar(
        title: Text(context.tr('Claims Listing')),
        actions: [
          IconButton(
            tooltip: context.tr('Retrieve'),
            icon: const Icon(Icons.cloud_download_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ClaimSearchPage()),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelStyle: const TextStyle(fontWeight: FontWeight.bold),
          tabs: [
            for (final tab in ClaimStatusTab.values)
              Tab(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(context.tr(tab.label).toUpperCase()),
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${_claims[tab]?.length ?? 0}',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: AppTextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: context.tr('Search by Claim Code or Insurance No'),
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (value) => setState(() => _searchQuery = value.trim()),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: ClaimListShimmer(count: 4),
                  )
                : TabBarView(
                    controller: _tabController,
                    children: [
                      for (final tab in ClaimStatusTab.values) _buildTab(tab),
                    ],
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNew,
        backgroundColor: CustomColors.BrandPurple,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: Text(context.tr('New Claim')),
      ),
    );
  }

  Widget _buildTab(ClaimStatusTab tab) {
    final claims = _filtered(tab);
    if (claims.isEmpty) {
      return Center(
        child: Text(
          context.tr('No ${tab.label} Claims Found'),
          style: const TextStyle(color: Colors.grey),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadData,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        itemCount: claims.length,
        itemBuilder: (context, index) {
          final claim = claims[index];
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              onTap: () => _open(claim, tab),
              title: Text(
                claim.claimCode,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: CustomColors.BrandPurple,
                ),
              ),
              subtitle: Text('${claim.date}\n${claim.insureeChfId}'),
              isThreeLine: true,
              trailing: Text(
                _money.format(claim.totalAmount),
                style: TextStyle(fontWeight: FontWeight.bold, color: tab.color),
              ),
            ),
          );
        },
      ),
    );
  }
}
