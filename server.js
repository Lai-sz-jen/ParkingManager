/**
 * 智慧停車場管理系統 - 後端 API Server
 * Node.js + Express + mysql2
 *
 * 啟動：
 *   npm install
 *   node server.js
 */

const express = require('express');
const mysql   = require('mysql2/promise');
const cors    = require('cors');
const path    = require('path');

const app  = express();
const PORT = process.env.PORT || 3000;

app.use(cors());
app.use(express.json());
app.use(express.static(path.join(__dirname, 'public')));

// ── 資料庫連線池 ──────────────────────────────────────────────
const pool = mysql.createPool({
  host    : process.env.DB_HOST     || 'localhost',
  user    : process.env.DB_USER     || 'root',
  password: process.env.DB_PASSWORD || 'Abc0966203851',
  database: process.env.DB_NAME     || 'parking_management',
  waitForConnections: true,
  connectionLimit   : 10,
});

// 工具：呼叫 Stored Procedure
async function callProc(name, params = []) {
  const placeholders = params.map(() => '?').join(', ');
  const sql = `CALL ${name}(${placeholders})`;
  const [rows] = await pool.execute(sql, params);
  return rows[0] ?? rows;  // 第一個 result set
}

// ── 路由 ─────────────────────────────────────────────────────

// --- 即時儀表板 ---
// GET /api/spots           全部車位（含狀態）
app.get('/api/spots', async (req, res) => {
  try {
    const [rows] = await pool.query(
      'SELECT spot_id, floor, zone, status, occupant FROM ParkingSpot ORDER BY zone, floor, spot_id'
    );
    res.json({ ok: true, data: rows });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// GET /api/spots/vacant    空車位
app.get('/api/spots/vacant', async (req, res) => {
  try {
    const rows = await callProc('proc_GetVacantSpot');
    res.json({ ok: true, data: rows });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// GET /api/stats           統計概覽
app.get('/api/stats', async (req, res) => {
  try {
    const [rows] = await pool.query(`
      SELECT
        COUNT(*) AS total,
        SUM(status='vacant')      AS vacant,
        SUM(status='occupied')    AS occupied,
        SUM(status='reserved')    AS reserved,
        SUM(status='maintenance') AS maintenance
      FROM ParkingSpot
    `);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// --- 進出場流程 ---
// POST /api/entry          車輛入場
app.post('/api/entry', async (req, res) => {
  const { plate } = req.body;
  if (!plate) return res.status(400).json({ ok: false, error: '缺少車牌' });
  try {
    const rows = await callProc('proc_VehicleEntry', [plate]);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// POST /api/spot-enter     車位攝影機：車輛停入
app.post('/api/spot-enter', async (req, res) => {
  const { plate, spot_id } = req.body;
  if (!plate || !spot_id) return res.status(400).json({ ok: false, error: '缺少參數' });
  try {
    const rows = await callProc('proc_SpotCameraEnter', [plate, spot_id]);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// POST /api/spot-leave     車位攝影機：車輛離開車位
app.post('/api/spot-leave', async (req, res) => {
  const { spot_id } = req.body;
  if (!spot_id) return res.status(400).json({ ok: false, error: '缺少車位編號' });
  try {
    const rows = await callProc('proc_SpotCameraLeave', [spot_id]);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// GET /api/billing/:recordId  計費預覽
app.get('/api/billing/:recordId', async (req, res) => {
  try {
    const rows = await callProc('proc_GetDataForBilling', [req.params.recordId]);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// POST /api/pay            繳費
app.post('/api/pay', async (req, res) => {
  const { record_id, amount } = req.body;
  if (!record_id || amount == null) return res.status(400).json({ ok: false, error: '缺少參數' });
  try {
    const rows = await callProc('proc_PayParkingFee', [record_id, amount]);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// POST /api/exit           車輛出場閘門
app.post('/api/exit', async (req, res) => {
  const { plate } = req.body;
  if (!plate) return res.status(400).json({ ok: false, error: '缺少車牌' });
  try {
    const rows = await callProc('proc_VehicleExitGate', [plate]);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// --- 查詢 ---
// GET /api/find/:plate     反向尋車
app.get('/api/find/:plate', async (req, res) => {
  try {
    const rows = await callProc('proc_GetActiveVehicleSpot', [req.params.plate]);
    res.json({ ok: true, data: rows });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// GET /api/record/now/:plate  當前停車紀錄
app.get('/api/record/now/:plate', async (req, res) => {
  try {
    const rows = await callProc('proc_VehicleRecordNow', [req.params.plate]);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// GET /api/history/:plate  歷史紀錄
app.get('/api/history/:plate', async (req, res) => {
  try {
    const rows = await callProc('proc_GetParkingRecord', [req.params.plate]);
    res.json({ ok: true, data: rows });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// --- 折抵 ---
// POST /api/discount       建立折扣
app.post('/api/discount', async (req, res) => {
  const { plate, amount, member_id } = req.body;
  if (!plate || amount == null) return res.status(400).json({ ok: false, error: '缺少參數' });
  try {
    const rows = await callProc('proc_CreateDiscount', [plate, amount, member_id ?? null]);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// --- 會員 ---
// POST /api/member         建立會員
app.post('/api/member', async (req, res) => {
  const { member_id, name, phone, email } = req.body;
  if (!member_id || !name || !phone) return res.status(400).json({ ok: false, error: '缺少必填欄位' });
  try {
    const rows = await callProc('proc_CreateMember', [member_id, name, phone, email ?? null]);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// GET /api/member/:memberId/vehicles  會員在場車輛
app.get('/api/member/:memberId/vehicles', async (req, res) => {
  try {
    const rows = await callProc('proc_MemberVehicleParking', [req.params.memberId]);
    res.json({ ok: true, data: rows });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// GET /api/members         全部會員
app.get('/api/members', async (req, res) => {
  try {
    const [rows] = await pool.query('SELECT * FROM Member ORDER BY created_at DESC');
    res.json({ ok: true, data: rows });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// --- 管理員 ---
// PATCH /api/spot/:spotId/status  修改車位狀態
app.patch('/api/spot/:spotId/status', async (req, res) => {
  const { status } = req.body;
  if (!status) return res.status(400).json({ ok: false, error: '缺少狀態' });
  try {
    const rows = await callProc('proc_ManagementSpotStatus', [req.params.spotId, status]);
    res.json({ ok: true, data: rows[0] });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// GET /api/records         所有停車紀錄（管理）
app.get('/api/records', async (req, res) => {
  try {
    const [rows] = await pool.query(`
      SELECT r.*, m.name AS member_name
      FROM ParkingRecord r
      LEFT JOIN Vehicle v ON v.license_plate = r.license_plate
      LEFT JOIN Member m ON m.member_id = v.member_id
      ORDER BY r.start_time DESC LIMIT 200
    `);
    res.json({ ok: true, data: rows });
  } catch (e) { res.status(500).json({ ok: false, error: e.message }); }
});

// ── 啟動 ─────────────────────────────────────────────────────
app.listen(PORT, () => {
  console.log(`🚗 智慧停車場 API 已啟動: http://localhost:${PORT}`);
});
