# 🚗 智慧停車場管理系統

第二組｜411377023方思涵、411377024侯宥駿、411377025賴思任、411377037林彥宇

---

## 系統架構

```
前端 (HTML/CSS/JS)  ←→  後端 (Node.js + Express)  ←→  資料庫 (MySQL)
     public/index.html        server.js                  parking_schema.sql
```

---

## 快速啟動

### 1. 安裝 MySQL（本機或 Docker）

**Option A：Docker（最快）**
```bash
docker run -d \
  --name parking-db \
  -e MYSQL_ROOT_PASSWORD=yourpassword \
  -e MYSQL_DATABASE=parking_management \
  -p 3306:3306 \
  mysql:8.0
```

**Option B：本機 MySQL**
```
安裝 MySQL 8.0 並確保服務啟動
```

### 2. 匯入資料庫 Schema

```bash
mysql -u root -p < parking_schema.sql
```
（輸入密碼後執行，會建立所有資料表、Stored Procedure、Trigger 與範例資料）

### 3. 安裝後端套件

```bash
npm install
```

### 4. 設定資料庫連線（可選）

預設連線為 `root@localhost`，密碼 `yourpassword`。
若需修改，設定環境變數：

```bash
export DB_HOST=localhost
export DB_USER=root
export DB_PASSWORD=yourpassword
export DB_NAME=parking_management
```
或直接修改 `server.js` 第 20 行的 pool 設定。

### 5. 啟動後端

```bash
node server.js
```

開啟瀏覽器前往 **http://localhost:3000**

---

## 功能對照

| 頁面         | 功能                                    | 對應 SP                          |
|--------------|-----------------------------------------|----------------------------------|
| 即時儀表板   | 全場車位狀態地圖 + 統計                 | `proc_GetVacantSpot`             |
| 進出場管理   | ①入場 ②停入車位 ③離開車位 ④出場放行    | `proc_VehicleEntry` 等           |
| 繳費 & 折抵  | 計費預覽、實收繳費、消費折抵            | `proc_GetDataForBilling` 等      |
| 反向尋車     | 輸入車牌，即時顯示停放位置              | `proc_GetActiveVehicleSpot`      |
| 歷史紀錄     | 依車牌查詢完整進出歷史                  | `proc_GetParkingRecord`          |
| 會員管理     | 建立會員、查詢在場車輛                  | `proc_CreateMember` 等           |
| 管理員       | 修改車位狀態、查看所有紀錄              | `proc_ManagementSpotStatus`      |

---

## API 端點清單

| Method | 路徑                           | 說明                    |
|--------|--------------------------------|-------------------------|
| GET    | /api/spots                     | 全部車位狀態            |
| GET    | /api/spots/vacant              | 空車位列表              |
| GET    | /api/stats                     | 統計概覽                |
| POST   | /api/entry                     | 車輛入場                |
| POST   | /api/spot-enter                | 車停妥綁定車位          |
| POST   | /api/spot-leave                | 車離開車位              |
| POST   | /api/exit                      | 出口閘門放行            |
| GET    | /api/find/:plate               | 反向尋車                |
| GET    | /api/record/now/:plate         | 當前停車紀錄            |
| GET    | /api/billing/:recordId         | 計費預覽                |
| POST   | /api/pay                       | 繳費                    |
| POST   | /api/discount                  | 新增折抵                |
| GET    | /api/history/:plate            | 歷史停車紀錄            |
| POST   | /api/member                    | 建立會員                |
| GET    | /api/members                   | 全部會員                |
| GET    | /api/member/:id/vehicles       | 會員在場車輛            |
| PATCH  | /api/spot/:spotId/status       | 修改車位狀態            |
| GET    | /api/records                   | 所有紀錄（管理員）      |

---

## 資料表關係

```
Member (1) ──< Vehicle (N)
Vehicle (N) >── ParkingRecord (N) ──< ParkingSpot (1)
ParkingRecord (1) ──< Discount (N)
Member (1) ──< Discount (N)
```

---

## 範例資料

Schema 已包含：
- 3 位會員（M001~M003）
- 4 輛車（含 1 台臨時客）
- 12 個車位（A/B/C 區）
- 3 筆在場紀錄 + 2 筆歷史紀錄
