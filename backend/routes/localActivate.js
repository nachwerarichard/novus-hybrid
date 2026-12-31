

const router = express.Router();

const ENV_PATH = path.join(__dirname, '..', '.env');

/**
 * Updates or appends KEY=VALUE entries in backend/.env safely.
 * Creates a one-time .env.bak before the first write.
 */
function persistEnvVars(updates) {
  let content = '';
  if (fs.existsSync(ENV_PATH)) {
    content = fs.readFileSync(ENV_PATH, 'utf8');
    const bakPath = `${ENV_PATH}.bak`;
    if (!fs.existsSync(bakPath)) {
      fs.writeFileSync(bakPath, content, 'utf8');
    }
  }

  const lines = content ? content.split(/\r?\n/) : [];
  const remaining = new Map(Object.entries(updates));

  const nextLines = lines.map((line) => {
    const match = line.match(/^([A-Z0-9_]+)=/);
    if (!match) return line;
    const key = match[1];
    if (!remaining.has(key)) return line;
    const val = remaining.get(key);
    remaining.delete(key);
    return `${key}=${val}`;
  });

  for (const [key, val] of remaining.entries()) {
    nextLines.push(`${key}=${val}`);
  }

  const cleaned = nextLines.join('\n').replace(/\n+$/, '\n');
  fs.writeFileSync(ENV_PATH, cleaned, 'utf8');
}

function createLocalActivateRouter({ Hotel, User, onSyncConfigUpdated }) {
  router.post('/api/local/activate', async (req, res) => {
    try {
      const { hotelId, syncKey, cloudBaseUrl } = req.body || {};

      if (!hotelId || !syncKey) {
        return res.status(400).json({ error: 'hotelId and syncKey are required.' });
      }

      const baseUrl = String(
        cloudBaseUrl || process.env.CLOUD_BASE_URL || ''
      ).replace(/\/+$/, '');

      if (!baseUrl) {
        return res.status(400).json({
          error: 'Cloud base URL is not configured (set CLOUD_BASE_URL or pass cloudBaseUrl).'
        });
      }

      // 1. Exchange credentials with cloud /api/sync/activate
      const activateUrl = `${baseUrl}/api/sync/activate`;
      const cloudRes = await fetch(activateUrl, {
        method: 'POST',
        signal: AbortSignal.timeout(10000),
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          hotelId: String(hotelId).trim(),
          syncKey: String(syncKey).trim()
        })
      });

      const payload = await cloudRes.json().catch(() => ({}));
      if (!cloudRes.ok) {
        return res.status(cloudRes.status).json({
          error: payload.error || `Cloud activation failed (HTTP ${cloudRes.status}).`
        });
      }

      const { hotel, initialAdmin } = payload;
      if (!hotel || !hotel._id) {
        return res.status(502).json({ error: 'Cloud response missing hotel profile.' });
      }

      // 2. Seed / upsert local Hotel record (keep cloud _id so hotelId matches everywhere)
      const hotelDoc = {
        _id: hotel._id,
        name: hotel.name,
        domainName: hotel.domainName ?? null,
        hotelCurrency: hotel.hotelCurrency || 'UGX',
        efrisConfig: hotel.efrisConfig || undefined,
        location: hotel.location || '',
        phoneNumber: hotel.phoneNumber || '',
        email: (hotel.email || '').toLowerCase()
      };

      await Hotel.findByIdAndUpdate(
        hotel._id,
        { $set: hotelDoc },
        { upsert: true, new: true, setDefaultsOnInsert: true }
      );

      // 3. Seed / upsert initial admin User using raw collection/updateOne
      //    so Mongoose pre('save') does NOT double-hash passwordHash.
      let seededAdminEmail = null;
      if (initialAdmin && initialAdmin.email && initialAdmin.passwordHash) {
        const normalizedEmail = String(initialAdmin.email).trim().toLowerCase();
        seededAdminEmail = normalizedEmail;

        await User.collection.updateOne(
          { email: normalizedEmail },
          {
            $setOnInsert: {
              createdAt: new Date()
            },
            $set: {
              hotelId: hotel._id,
              username: initialAdmin.username || normalizedEmail,
              email: normalizedEmail,
              password: initialAdmin.passwordHash,
              role: initialAdmin.role || 'admin',
              isInitial: true,
              mustChangePassword: Boolean(initialAdmin.mustChangePassword ?? true),
              status: initialAdmin.status || 'active',
              updatedAt: new Date()
            }
          },
          { upsert: true }
        );
      }

      // 4. Persist sync credentials to backend/.env & process.env
      const syncPushUrl = `${baseUrl}/api/sync/push`;
      const envUpdates = {
        PROPERTY_ID: String(hotel._id),
        CLOUD_BASE_URL: baseUrl,
        CLOUD_SYNC_URL: syncPushUrl,
        CLOUD_SYNC_KEY: String(syncKey).trim(),
        CLOUD_SYNC_ENABLED: 'true'
      };

      persistEnvVars(envUpdates);
      Object.assign(process.env, envUpdates);

      if (typeof onSyncConfigUpdated === 'function') {
        onSyncConfigUpdated(envUpdates);
      }

      return res.status(200).json({
        message: 'Local hub activated and seeded successfully.',
        hotelId: String(hotel._id),
        hotelName: hotel.name,
        adminEmail: seededAdminEmail,
        cloudSyncEnabled: true
      });
    } catch (err) {
      console.error('[LocalActivate] Error:', err);
      const isTimeout = err?.name === 'TimeoutError' || err?.name === 'AbortError';
      return res.status(isTimeout ? 504 : 500).json({
        error: isTimeout
          ? 'Timed out reaching cloud activation server.'
          : 'Failed to activate local hub.',
        details: err.message
      });
    }
  });

  return router;
}

module.exports = createLocalActivateRouter;
