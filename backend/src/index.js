const crypto = require('crypto');
const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');

const { pool, initDb } = require('./db');
const { hasSmtpConfig, sendResetCodeEmail } = require('./mailer');

const PORT = Number(process.env.PORT || 8095);
const JWT_SECRET =
  process.env.JWT_SECRET || 'hammo_local_dev_jwt_secret_change_in_prod';
const JWT_EXPIRES_IN = process.env.JWT_EXPIRES_IN || '30d';
const RESET_TTL_MIN = Math.max(1, Number(process.env.RESET_TOKEN_TTL_MIN || 15));
const DEV_RESET_PREVIEW =
  String(process.env.DEV_RESET_PREVIEW || 'true').toLowerCase() === 'true';

const app = express();
app.use(helmet());
app.use(cors());
app.use(express.json({ limit: '64kb' }));

function normalizeEmail(email) {
  return String(email || '').trim().toLowerCase();
}

function isValidEmail(email) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
}

function hashCode(code) {
  return crypto
    .createHash('sha256')
    .update(`${JWT_SECRET}::${String(code).trim()}`)
    .digest('hex');
}

function signToken(user) {
  return jwt.sign(
    { sub: user.id, email: user.email },
    JWT_SECRET,
    { expiresIn: JWT_EXPIRES_IN },
  );
}

function serializeUser(row) {
  return {
    id: row.id,
    name: row.name,
    email: row.email,
    phone: row.phone || '',
    chipId: row.chip_id || 'hammo',
    createdAt: row.created_at,
  };
}

function authRequired(req, res, next) {
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
  if (!token) {
    return res.status(401).json({
      success: false,
      message: 'Thiếu token xác thực',
    });
  }
  try {
    const payload = jwt.verify(token, JWT_SECRET);
    req.userId = payload.sub;
    return next();
  } catch {
    return res.status(401).json({
      success: false,
      message: 'Phiên đăng nhập đã hết hạn hoặc không hợp lệ',
    });
  }
}

app.get('/health', async (_req, res) => {
  try {
    await pool.query('SELECT 1');
    res.json({
      ok: true,
      service: 'hammo-auth-api',
      db: 'up',
      smtpConfigured: hasSmtpConfig(),
    });
  } catch (err) {
    res.status(503).json({
      ok: false,
      service: 'hammo-auth-api',
      db: 'down',
      error: err.message,
    });
  }
});

app.post('/api/auth/register', async (req, res) => {
  try {
    const name = String(req.body?.name || '').trim();
    const email = normalizeEmail(req.body?.email);
    const phone = String(req.body?.phone || '').trim();
    const password = String(req.body?.password || '');
    const chipId = String(req.body?.chipId || 'hammo').trim() || 'hammo';

    if (name.length < 2) {
      return res.status(400).json({
        success: false,
        message: 'Họ tên tối thiểu 2 ký tự',
      });
    }
    if (!isValidEmail(email)) {
      return res.status(400).json({
        success: false,
        message: 'Email không hợp lệ',
      });
    }
    if (password.length < 6) {
      return res.status(400).json({
        success: false,
        message: 'Mật khẩu tối thiểu 6 ký tự',
      });
    }

    const existing = await pool.query(
      'SELECT id FROM users WHERE email = $1',
      [email],
    );
    if (existing.rows.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Email đã được đăng ký',
      });
    }

    const passwordHash = await bcrypt.hash(password, 10);
    const inserted = await pool.query(
      `INSERT INTO users (name, email, phone, password_hash, chip_id)
       VALUES ($1, $2, $3, $4, $5)
       RETURNING id, name, email, phone, chip_id, created_at`,
      [name, email, phone, passwordHash, chipId],
    );

    const user = serializeUser(inserted.rows[0]);
    const token = signToken(user);
    return res.status(201).json({
      success: true,
      data: { token, user },
    });
  } catch (err) {
    console.error('[register]', err);
    return res.status(500).json({
      success: false,
      message: 'Lỗi máy chủ khi đăng ký',
    });
  }
});

app.post('/api/auth/login', async (req, res) => {
  try {
    const email = normalizeEmail(req.body?.email);
    const password = String(req.body?.password || '');

    if (!isValidEmail(email) || !password) {
      return res.status(400).json({
        success: false,
        message: 'Vui lòng nhập email và mật khẩu',
      });
    }

    const result = await pool.query(
      'SELECT id, name, email, phone, password_hash, chip_id, created_at FROM users WHERE email = $1',
      [email],
    );
    if (result.rows.length === 0) {
      return res.status(401).json({
        success: false,
        message: 'Email hoặc mật khẩu không đúng',
      });
    }

    const row = result.rows[0];
    const ok = await bcrypt.compare(password, row.password_hash);
    if (!ok) {
      return res.status(401).json({
        success: false,
        message: 'Email hoặc mật khẩu không đúng',
      });
    }

    const user = serializeUser(row);
    const token = signToken(user);
    return res.json({
      success: true,
      data: { token, user },
    });
  } catch (err) {
    console.error('[login]', err);
    return res.status(500).json({
      success: false,
      message: 'Lỗi máy chủ khi đăng nhập',
    });
  }
});

async function getProfileHandler(req, res) {
  try {
    const result = await pool.query(
      'SELECT id, name, email, phone, chip_id, created_at FROM users WHERE id = $1',
      [req.userId],
    );
    if (result.rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Không tìm thấy tài khoản',
      });
    }
    return res.json({
      success: true,
      data: { user: serializeUser(result.rows[0]) },
    });
  } catch (err) {
    console.error('[me]', err);
    return res.status(500).json({
      success: false,
      message: 'Lỗi máy chủ',
    });
  }
}

app.get('/api/auth/me', authRequired, getProfileHandler);
app.get('/api/auth/profile', authRequired, getProfileHandler);

app.put('/api/auth/chip-id', authRequired, async (req, res) => {
  try {
    const chipId = String(req.body?.chipId || '').trim();
    if (!chipId) {
      return res.status(400).json({
        success: false,
        message: 'Chip ID không được để trống',
      });
    }

    const result = await pool.query(
      `UPDATE users
       SET chip_id = $1, updated_at = NOW()
       WHERE id = $2
       RETURNING id, name, email, phone, chip_id, created_at`,
      [chipId, req.userId],
    );
    if (result.rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Không tìm thấy tài khoản',
      });
    }
    return res.json({
      success: true,
      data: { user: serializeUser(result.rows[0]) },
    });
  } catch (err) {
    console.error('[chip-id]', err);
    return res.status(500).json({
      success: false,
      message: 'Không cập nhật được Chip ID',
    });
  }
});

app.post('/api/auth/forgot-password', async (req, res) => {
  try {
    const email = normalizeEmail(req.body?.email);
    if (!isValidEmail(email)) {
      return res.status(400).json({
        success: false,
        message: 'Email không hợp lệ',
      });
    }

    const userRes = await pool.query(
      'SELECT id, name, email FROM users WHERE email = $1',
      [email],
    );

    if (userRes.rows.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Email chưa được đăng ký',
      });
    }

    const user = userRes.rows[0];
    const code = String(crypto.randomInt(100000, 999999));
    const expiresAt = new Date(Date.now() + RESET_TTL_MIN * 60 * 1000);

    await pool.query(
      'UPDATE password_resets SET used = TRUE WHERE email = $1 AND used = FALSE',
      [email],
    );
    await pool.query(
      `INSERT INTO password_resets (user_id, email, code_hash, expires_at)
       VALUES ($1, $2, $3, $4)`,
      [user.id, email, hashCode(code), expiresAt],
    );

    const mailRes = await sendResetCodeEmail({
      to: email,
      name: user.name,
      code,
      ttlMin: RESET_TTL_MIN,
    });

    const data = {
      expiresInMinutes: RESET_TTL_MIN,
      delivery: mailRes.sentViaSmtp ? 'smtp' : 'dev-log',
    };
    if (!mailRes.sentViaSmtp && DEV_RESET_PREVIEW) {
      data.devResetCode = code;
    }

    return res.json({
      success: true,
      message: mailRes.sentViaSmtp
        ? 'Đã gửi mã xác nhận qua email'
        : 'Đã tạo mã xác nhận (xem log server hoặc devResetCode)',
      data,
    });
  } catch (err) {
    console.error('[forgot-password]', err);
    return res.status(500).json({
      success: false,
      message: 'Lỗi máy chủ khi tạo mã khôi phục',
    });
  }
});

app.post('/api/auth/reset-password', async (req, res) => {
  try {
    const email = normalizeEmail(req.body?.email);
    const code = String(req.body?.code || '').trim();
    const newPassword = String(req.body?.newPassword || '');

    if (!isValidEmail(email) || !code) {
      return res.status(400).json({
        success: false,
        message: 'Vui lòng nhập email và mã xác nhận',
      });
    }
    if (newPassword.length < 6) {
      return res.status(400).json({
        success: false,
        message: 'Mật khẩu mới tối thiểu 6 ký tự',
      });
    }

    const resetRes = await pool.query(
      `SELECT id, user_id, code_hash, expires_at
       FROM password_resets
       WHERE email = $1 AND used = FALSE
       ORDER BY created_at DESC
       LIMIT 1`,
      [email],
    );

    if (resetRes.rows.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'Không có yêu cầu đặt lại mật khẩu hợp lệ',
      });
    }

    const resetRow = resetRes.rows[0];
    if (new Date(resetRow.expires_at).getTime() < Date.now()) {
      return res.status(400).json({
        success: false,
        message: 'Mã xác nhận đã hết hạn',
      });
    }
    if (resetRow.code_hash !== hashCode(code)) {
      return res.status(400).json({
        success: false,
        message: 'Mã xác nhận không đúng',
      });
    }

    const newHash = await bcrypt.hash(newPassword, 10);
    await pool.query(
      'UPDATE users SET password_hash = $1, updated_at = NOW() WHERE id = $2',
      [newHash, resetRow.user_id],
    );
    await pool.query('UPDATE password_resets SET used = TRUE WHERE id = $1', [
      resetRow.id,
    ]);

    return res.json({
      success: true,
      message: 'Đặt lại mật khẩu thành công',
    });
  } catch (err) {
    console.error('[reset-password]', err);
    return res.status(500).json({
      success: false,
      message: 'Lỗi máy chủ khi đặt lại mật khẩu',
    });
  }
});

initDb()
  .then(() => {
    app.listen(PORT, '0.0.0.0', () => {
      console.log(`[HTTP] HamMo Auth API listening on :${PORT}`);
    });
  })
  .catch((err) => {
    console.error('[FATAL] Failed to start server:', err);
    process.exit(1);
  });
