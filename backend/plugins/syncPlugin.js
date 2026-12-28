// backend/plugins/syncPlugin.js
const crypto = require('crypto');

const SYNC_MUTATION_OPS = [
  'updateOne',
  'updateMany',
  'findOneAndUpdate',
  'replaceOne'
];

/**
 * Reusable Mongoose plugin for Novus CloudPMS local-to-cloud sync.
 * Adds:
 *  - syncId (immutable UUID string, unique sparse index)
 *  - syncedAt (Date | null, indexed with updatedAt for pending-sync queries)
 *  - timestamps (createdAt, updatedAt)
 *  - mutation hooks so updateOne/findOneAndUpdate also bump updatedAt
 */
function syncPlugin(schema, options = {}) {
  const {
    uniqueSyncId = true,
    bumpUpdatedAtOnMutations = true
  } = options;

  // 1. Add sync fields if not already defined on the schema
  if (!schema.path('syncId')) {
    schema.add({
      syncId: {
        type: String,
        default: () => crypto.randomUUID(),
        immutable: true,
        index: uniqueSyncId ? { unique: true, sparse: true } : true
      }
    });
  }

  if (!schema.path('syncedAt')) {
    schema.add({
      syncedAt: {
        type: Date,
        default: null
      }
    });
  }

  // 2. Ensure createdAt / updatedAt timestamps are enabled
  schema.set('timestamps', true);

  // 3. Compound index for fast pending-sync scans ({ syncedAt, updatedAt })
  schema.index({ syncedAt: 1, updatedAt: 1 });

  // 4. Backfill syncId on legacy/imported docs before validation
  schema.pre('validate', function ensureSyncId(next) {
    if (!this.syncId) {
      this.syncId = crypto.randomUUID();
    }
    next();
  });

  // 5. Keep updatedAt moving on atomic query updates (matches your runCloudSync filter)
  if (bumpUpdatedAtOnMutations) {
    for (const op of SYNC_MUTATION_OPS) {
      schema.pre(op, function bumpUpdatedAt(next) {
        const now = new Date();
        const update = this.getUpdate();

        if (!update || Array.isArray(update)) {
          return next();
        }

        // Do not overwrite updatedAt when the sync worker is only marking syncedAt
        const setObj = update.$set;
        const keys = setObj ? Object.keys(setObj) : [];
        const isOnlySyncAck =
          keys.length > 0 && keys.every((k) => k === 'syncedAt');

        if (isOnlySyncAck) {
          return next();
        }

        update.$set = {
          ...(setObj || {}),
          updatedAt: now
        };
        this.setUpdate(update);
        next();
      });
    }
  }
}

module.exports = syncPlugin;