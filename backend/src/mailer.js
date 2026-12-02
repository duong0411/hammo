const nodemailer = require('nodemailer');

function hasSmtpConfig() {
  return Boolean(
    process.env.SMTP_HOST &&
      process.env.SMTP_USER &&
      process.env.SMTP_PASS,
  );
}

async function sendResetCodeEmail({ to, name, code, ttlMin }) {
  if (!hasSmtpConfig()) {
    console.log(
      `[DEV-MAIL] Password reset code for ${to} (${name || 'user'}): ${code} (expires in ${ttlMin} min)`,
    );
    return { sentViaSmtp: false };
  }

  const transporter = nodemailer.createTransport({
    host: process.env.SMTP_HOST,
    port: Number(process.env.SMTP_PORT || 587),
    secure: String(process.env.SMTP_SECURE || 'false') === 'true',
    auth: {
      user: process.env.SMTP_USER,
      pass: process.env.SMTP_PASS,
    },
  });

  await transporter.sendMail({
    from: process.env.SMTP_FROM || 'HamMo Safety <no-reply@hammo.local>',
    to,
    subject: 'HamMo Safety - Ma dat lai mat khau',
    text:
      `Xin chao ${name || 'ban'},\n\n` +
      `Ma xac nhan dat lai mat khau cua ban la: ${code}\n` +
      `Ma co hieu luc trong ${ttlMin} phut.\n\n` +
      `Neu ban khong yeu cau, vui long bo qua email nay.`,
  });

  return { sentViaSmtp: true };
}

module.exports = { hasSmtpConfig, sendResetCodeEmail };
