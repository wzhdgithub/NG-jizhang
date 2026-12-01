part of 'drift_ledger_repository.dart';

typedef ReceiptImage = ({Uint8List image, Uint8List thumbnail});
typedef BillAttachment = ({String id, Uint8List thumbnail});

extension LedgerAttachments on DriftLedgerRepository {
  Future<List<BillAttachment>> attachments(String transactionId) async => [
    for (final row in await _db.rows(
      '''
      SELECT id, thumbnail FROM attachments WHERE transaction_id = ? ORDER BY created_at, id
    ''',
      [transactionId],
    ))
      (id: row.read<String>('id'), thumbnail: row.read<Uint8List>('thumbnail')),
  ];

  Future<Uint8List?> attachmentImage(String transactionId, String id) async =>
      (await _db.one(
        'SELECT image FROM attachments WHERE transaction_id = ? AND id = ?',
        [transactionId, id],
      ))?.read<Uint8List>('image');

  Future<void> addAttachment(String transactionId, ReceiptImage image) =>
      _db.transaction(() async {
        final entry = await _entry(transactionId);
        final count = (await _db.one(
          'SELECT COUNT(*) AS total FROM attachments WHERE transaction_id = ?',
          [transactionId],
        ))!.read<int>('total');
        if (entry.deletedAt != null ||
            count >= 12 ||
            image.image.isEmpty ||
            image.image.length > 4194304 ||
            image.thumbnail.isEmpty ||
            image.thumbnail.length > 524288) {
          throw const LedgerException(LedgerError.invalidManagement);
        }
        final attachmentId = DriftLedgerRepository._uuid.v4();
        await _db.customStatement(
          '''
          INSERT INTO attachments (id, transaction_id, image, thumbnail, created_at)
          VALUES (?, ?, ?, ?, ?)
        ''',
          [
            attachmentId,
            transactionId,
            image.image,
            image.thumbnail,
            _clock().millisecondsSinceEpoch,
          ],
        );
        if (_db.schemaVersion >= 7) {
          await _db.customStatement(
            'INSERT INTO sync_assets (attachment_id, transaction_id, removed) VALUES (?, ?, 0)',
            [attachmentId, transactionId],
          );
        }
      });

  Future<void> removeAttachment(String transactionId, String id) =>
      _db.transaction(() async {
        if ((await _entry(transactionId)).deletedAt != null) {
          throw const LedgerException(LedgerError.deletedTransaction);
        }
        final exists = await _db.one(
          'SELECT id FROM attachments WHERE transaction_id = ? AND id = ?',
          [transactionId, id],
        );
        if (exists == null) return;
        await _db.customStatement(
          'DELETE FROM attachments WHERE transaction_id = ? AND id = ?',
          [transactionId, id],
        );
        if (_db.schemaVersion >= 7) {
          await _db.customStatement(
            'INSERT INTO sync_assets (attachment_id, transaction_id, removed) VALUES (?, ?, 1)',
            [id, transactionId],
          );
          await _db.customStatement(
            'INSERT OR IGNORE INTO sync_asset_tombstones VALUES (?, ?)',
            [id, transactionId],
          );
        }
      });
}
