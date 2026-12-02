// --------------------------
//
// 実行ユーザーは ***********@hokkaido-c.ed.jp でデプロイすること
//
// 2024/5　初版　北海道静内農業高等学校
// 2025/3　更新　
// 2026/3　更新 Rev.45 ・・・ほとんど初版の原型ありません、AIで最適化繰り返してます
//
// doGet + Discord通知 + ロック機構
//　改修予定
// doPost() にする
// --------------------------
function doGet(e) {
  // 同時アクセス防止のため、ドキュメントロックを取得
  const lock = LockService.getDocumentLock();
  lock.waitLock(5000); // 最大5秒待機

  try {
    // --------------------------
    // 1. データ取得 (data0～data9)
    // --------------------------
    const values = [];
    for (let i = 0; i <= 9; i++) {
      // URLパラメータから data0～data9 を取得
      // なければ空文字を入れる
      values.push(e.parameter['data' + i] || '');
    }
    const data9 = values[9]; // 重複チェック用の値

    // --------------------------
    // 2. シート参照
    // --------------------------
    const sheet = SpreadsheetApp.getActiveSpreadsheet().getSheetByName("RawData");
    if (!sheet) throw new Error("RawData シートが存在しません。");

    // --------------------------
    // 3. 重複チェック（直近10行だけ確認）
    // --------------------------
    const lastRow = sheet.getLastRow();
    const startRow = Math.max(lastRow - 9, 1); // 直近10行の開始行
    const data = sheet.getRange(startRow, 1, Math.min(10, lastRow), sheet.getLastColumn()).getValues();
    if (data.some(row => row[10] === data9)) {
      // 既に同じ値がある場合は処理終了
      return ContentService.createTextOutput(JSON.stringify({ message: "重複しています" }))
                           .setMimeType(ContentService.MimeType.JSON);
    }

    // --------------------------
    // 4. 異常値チェック (data1～data5)　・・・ラズパイ側でチェックに変更
    // --------------------------
    //for (let i = 1; i <= 5; i++) {
    //  const val = parseFloat(values[i]);
    //  if (!isNaN(val) && val > 100) {
    //    return ContentService.createTextOutput(JSON.stringify({ message: `異常値のため記録しません（data${i}=${val}）` }))
    //                         .setMimeType(ContentService.MimeType.JSON);
    //  }
    //}

    // --------------------------
    // 5. 正常データを記録
    // 1列目に timestamp (Dateオブジェクト)
    // --------------------------
    const ts = new Date(); // 現在日時（日本時間はスクリプト設定で管理）
    sheet.appendRow([ts].concat(values)); // 1列目: timestamp、2列目以降: data0～data9

    // --------------------------
    // 6. 温度チェック + Discord通知
    // --------------------------
    const temp = parseFloat(values[1]); // data1 は温度
    checkTemperatureAndNotify(temp);

    // --------------------------
    // 7. 成功レスポンス
    // --------------------------
    return ContentService.createTextOutput(JSON.stringify({ message: "実行されました" }))
                         .setMimeType(ContentService.MimeType.JSON);

  } catch (err) {
    // エラー発生時のレスポンス
    return ContentService.createTextOutput(JSON.stringify({ message: "エラー: " + err }))
                         .setMimeType(ContentService.MimeType.JSON);

  } finally {
    // ロック解除
    lock.releaseLock();
  }
}

// --------------------------
//
// 温度チェック + Discord通知
//
// discord に登録する場合はアプリをインストールした後、次のurlから
// https://discord.gg/KEYKEYKEY
//　公開しないこと
// --------------------------
function checkTemperatureAndNotify(temp) {
  try {
    const ss = SpreadsheetApp.getActiveSpreadsheet();
    const thresholdSheet = ss.getSheetByName("Thresholds");
    const low = thresholdSheet.getRange("A2").getValue();  // 低温しきい値
    const high = thresholdSheet.getRange("B2").getValue(); // 高温しきい値
    const webhookUrl = "https://discord.com/api/webhooks/IDIDID/KEYKEYKEY"; // 公開注意

    let message = "";
    if (temp < low) {
      message = `❄️ 注意：温度が低すぎます！ 現在 ${temp}℃（しきい値 ${low}℃ 未満）`;
    } else if (temp > high) {
      message = `🔥 注意：温度が高すぎます！ 現在 ${temp}℃（しきい値 ${high}℃ 超え）`;
    }

    if (message !== "") {
      // Discord Webhook に通知
      UrlFetchApp.fetch(webhookUrl, {
        method: "post",
        contentType: "application/json",
        payload: JSON.stringify({ content: message })
      });
      Logger.log("Discord通知送信: " + message);
    }

  } catch (err) {
    Logger.log("Discord通知エラー: " + err);
  }
}
