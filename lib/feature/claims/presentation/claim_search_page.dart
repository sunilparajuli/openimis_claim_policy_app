import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:openimis_claim_policy_app/core/config/currency_provider.dart';
import 'package:openimis_claim_policy_app/core/localization/app_localizations.dart';
import 'package:openimis_claim_policy_app/data/remote/api/error/api_error.dart';
import 'package:openimis_claim_policy_app/feature/claims/models/remote_claim.dart';
import 'package:openimis_claim_policy_app/feature/claims/presentation/claim_review_page.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_repository.dart';
import 'package:openimis_claim_policy_app/feature/claims/repositories/claim_setup_repository.dart';
import 'package:openimis_claim_policy_app/feature/shared/providers/user_session_provider.dart';
import 'package:openimis_claim_policy_app/feature/shared/widgets/app_widgets.dart';

/// APK `SearchClaimsActivity` (Retrieve): status, visit date from/to and
/// processed date from/to -> `GetClaims` for the claim administrator.
class ClaimSearchPage extends ConsumerStatefulWidget {
  const ClaimSearchPage({super.key});

  @override
  ConsumerState<ClaimSearchPage> createState() => _ClaimSearchPageState();
}

class _ClaimSearchPageState extends ConsumerState<ClaimSearchPage> {
  RemoteClaimStatus? _status;
  DateTime? _visitFrom;
  DateTime? _visitTo;
  DateTime? _processedFrom;
  DateTime? _processedTo;
  bool _searching = false;
  List<RemoteClaim>? _results;

  void _clear() => setState(() {
    _status = null;
    _visitFrom = null;
    _visitTo = null;
    _processedFrom = null;
    _processedTo = null;
  });

  Future<void> _search() async {
    final code =
        ref.read(userSessionProvider).value?.claimAdminCode ??
        ref.read(claimMasterDataStoreProvider).value?.administrator.code ??
        '';
    setState(() => _searching = true);
    try {
      final claims = await ref
          .read(claimRepositoryProvider)
          .fetchClaims(
            claimAdministratorCode: code,
            status: _status,
            visitDateFrom: _visitFrom,
            visitDateTo: _visitTo,
            processedDateFrom: _processedFrom,
            processedDateTo: _processedTo,
          );
      if (!mounted) return;
      setState(() => _results = claims);
      if (claims.isEmpty) {
        await showAppFeedbackDialog(
          context: context,
          type: AppFeedbackType.info,
          message: context.tr('No claim found.'),
        );
      }
    } catch (error) {
      if (!mounted) return;
      final detail = error is ApiError ? error.message : error.toString();
      await showAppFeedbackDialog(
        context: context,
        type: AppFeedbackType.error,
        message:
            '${context.tr('Error occurred while processing data')}: $detail',
      );
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final money = ref.watch(moneyFormatterProvider);
    final now = DateTime.now();
    Widget date(String label, DateTime? value, ValueChanged<DateTime> set) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppDateField(
            labelText: context.tr(label),
            value: value,
            firstDate: DateTime(2000),
            lastDate: DateTime(now.year + 1, 12, 31),
            onChanged: (picked) => setState(() => set(picked)),
          ),
        );
    final results = _results;
    return Scaffold(
      appBar: AppAppBar(title: Text(context.tr('Search Claims'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppDropdownField<RemoteClaimStatus?>(
            value: _status,
            decoration: InputDecoration(labelText: context.tr('Claim Status')),
            items: [
              DropdownMenuItem(
                value: null,
                child: Text(context.tr('Select claim status')),
              ),
              for (final status in RemoteClaimStatus.values.where(
                (status) => status != RemoteClaimStatus.rejected,
              ))
                DropdownMenuItem(
                  value: status,
                  child: Text(context.tr(status.label)),
                ),
              DropdownMenuItem(
                value: RemoteClaimStatus.rejected,
                child: Text(context.tr(RemoteClaimStatus.rejected.label)),
              ),
            ],
            onChanged: (status) => setState(() => _status = status),
          ),
          const SizedBox(height: 12),
          date('Visit Date From', _visitFrom, (value) => _visitFrom = value),
          date('Visit Date To', _visitTo, (value) => _visitTo = value),
          date(
            'Processed Date From',
            _processedFrom,
            (value) => _processedFrom = value,
          ),
          date(
            'Processed Date To',
            _processedTo,
            (value) => _processedTo = value,
          ),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  variant: AppButtonVariant.secondary,
                  onPressed: _searching ? null : _clear,
                  child: Text(context.tr('Clear')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AppButton(
                  variant: AppButtonVariant.primary,
                  onPressed: _searching ? null : _search,
                  isLoading: _searching,
                  icon: const Icon(Icons.search),
                  label: Text(context.tr('Search')),
                ),
              ),
            ],
          ),
          if (results != null && results.isNotEmpty) ...[
            const SizedBox(height: 16),
            for (final claim in results)
              Card(
                child: ListTile(
                  title: Text(claim.code),
                  subtitle: Text(
                    '${claim.insureeChfId} · ${claim.patientName}\n'
                    '${claim.status == null ? '' : context.tr(claim.status!.label)}',
                  ),
                  isThreeLine: true,
                  trailing: Text(money.format(claim.claimed ?? 0)),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ClaimReviewPage(claim: claim),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
