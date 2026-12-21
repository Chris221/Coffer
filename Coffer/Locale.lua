local _, ns = ...
-- Every piece of Coffer's own text goes through L (or Ln for counts).
-- The English line is both the key and the fallback; a row holds the nine
-- translations in the client column order below.
local Locale = {}
ns.Locale = Locale

Locale.COLUMNS = { deDE = 1, frFR = 2, esES = 3, esMX = 3, ptBR = 4, itIT = 5,
                   ruRU = 6, koKR = 7, zhCN = 8, zhTW = 9 }

local rows = {}
local column = nil
local markFn = nil

-- English, German, French, Spanish, Portuguese, Italian, Russian, Korean, Simplified and Traditional Chinese
local duplicates = {}
local repeated = {}
local code = nil

function Locale.add(english, ...)
  if rows[english] and not repeated[english] then
    repeated[english] = true
    duplicates[#duplicates + 1] = english
  end
  rows[english] = { n = select("#", ...), ... }
end

function Locale.Rows()
  return rows
end

function Locale.Duplicates()
  return duplicates
end

function Locale.Code()
  return code
end

function Locale.Use(newCode)
  column = Locale.COLUMNS[newCode]
  code = column and newCode or nil
  return column ~= nil
end

-- Test hook: fn(english) returns the shown text; nil turns it off.
function Locale.Mark(fn)
  markFn = fn
end

local function fill(text, values)
  if not values then return text end
  return (text:gsub("{([%a_]+)}", function(name)
    local v = values[name]
    if v == nil then return nil end
    return tostring(v)
  end))
end

function ns.L(english, values)
  local text
  if markFn then
    text = markFn(english)
  else
    local row = column and rows[english]
    text = row and row[column] or english
  end
  return fill(text, values)
end

function ns.Ln(one, other, n, values)
  local v = {}
  if values then for k, x in pairs(values) do v[k] = x end end
  if v.n == nil then v.n = n end
  return ns.L(n == 1 and one or other, v)
end

local add = Locale.add

-- UI.lua
add("Herbing", "Kräuterkunde", "Herboristerie", "Herboristería", "Herborismo", "Erbalismo", "Травничество", "약초채집", "草药学", "草藥學")
add("Mining", "Bergbau", "Minage", "Minería", "Mineração", "Estrazione", "Горное дело", "채광", "采矿", "採礦")
add("Skinning", "Kürschnerei", "Dépeçage", "Desuello", "Esfolamento", "Scuoiatura", "Снятие шкур", "무두질", "剥皮", "剝皮")
add("Fishing", "Angeln", "Pêche", "Pesca", "Pesca", "Pesca", "Рыбная ловля", "낚시", "钓鱼", "釣魚")
add("Mob drops", "Beute von Gegnern", "Butin des monstres", "Botín de enemigos", "Saque de inimigos", "Bottino dai nemici", "Добыча с противников", "몬스터 전리품", "怪物掉落", "怪物掉落")
add("Chests & containers", "Truhen & Behälter", "Coffres et conteneurs", "Cofres y contenedores", "Baús e recipientes", "Forzieri e contenitori", "Сундуки и контейнеры", "상자 및 보관함", "宝箱和容器", "寶箱和容器")
add("Quests", "Quests", "Quêtes", "Misiones", "Missões", "Missioni", "Задания", "퀘스트", "任务", "任務")
add("Flipping", "Wiederverkauf", "Revente", "Reventa", "Revenda", "Rivendita", "Перепродажа", "되팔기", "倒卖", "倒賣")
add("Crafted", "Herstellung", "Fabrication", "Fabricación", "Criação", "Creazione", "Изготовление", "제작", "制造", "製作")
add("Trades", "Handel", "Échanges", "Intercambios", "Negociações", "Scambi", "Обмен", "거래", "交易", "交易")
add("Mail", "Post", "Courrier", "Correo", "Correio", "Posta", "Почта", "우편", "邮件", "郵件")
add("Looted coin", "Erbeutetes Geld", "Argent ramassé", "Monedas del botín", "Moedas saqueadas", "Monete del bottino", "Добытые деньги", "획득한 금화", "拾取的金币", "拾取的金幣")
add("Already owned", "Schon im Besitz", "Déjà possédé", "Ya poseído", "Já possuído", "Già posseduto", "Уже имелось", "기존 보유", "原有物品", "原有物品")
add("Other income", "Sonstige Einnahmen", "Autres revenus", "Otros ingresos", "Outras receitas", "Altre entrate", "Прочий доход", "기타 수입", "其他收入", "其他收入")
add("Gear resold", "Weiterverkaufte Ausrüstung", "Équipement revendu", "Equipo revendido", "Equipamento revendido", "Equipaggiamento rivenduto", "Продажа экипировки", "장비 재판매", "装备转卖", "裝備轉賣")
add("{origin} (estimated)", "{origin} (geschätzt)", "{origin} (estimation)", "{origin} (estimación)", "{origin} (estimativa)", "{origin} (stima)", "{origin} (оценка)", "{origin} (추정)", "{origin}（估算）", "{origin}（估算）")
add("Vendor purchases", "Händlerkäufe", "Achats aux marchands", "Compras a vendedores", "Compras de vendedores", "Acquisti dai mercanti", "Покупки у торговцев", "상인 구매", "商人购买", "商人購買")
add("Repairs", "Reparaturen", "Réparations", "Reparaciones", "Reparos", "Riparazioni", "Ремонт", "수리", "修理", "修理")
add("AH deposits", "AH-Anzahlungen", "Dépôts HV", "Depósitos de subasta", "Depósitos do leilão", "Depositi d'asta", "Залоги аукциона", "경매장 보증금", "拍卖行保证金", "拍賣場保證金")
add("AH purchases", "AH-Käufe", "Achats HV", "Compras en subasta", "Compras no leilão", "Acquisti all'asta", "Покупки на аукционе", "경매장 구매", "拍卖行购买", "拍賣場購買")
add("Postage", "Porto", "Frais de port", "Franqueo", "Postagem", "Affrancatura", "Почтовые расходы", "우편 요금", "邮资", "郵資")
add("COD paid", "Bezahlte Nachnahmen", "Contre-remboursements payés", "Contra reembolso pagado", "Cobrança na entrega paga", "Contrassegni pagati", "Наложенные платежи", "대금 청구 지불", "付款取信", "貨到付款")
add("Training", "Ausbildung", "Entraînement", "Entrenamiento", "Treinamento", "Addestramento", "Обучение", "훈련", "训练", "訓練")
add("Flights", "Flüge", "Vols", "Vuelos", "Voos", "Voli", "Полёты", "비행", "飞行", "飛行")
add("Other", "Sonstiges", "Autre", "Otros", "Outros", "Altro", "Прочее", "기타", "其他", "其他")
add("Transmog", "Transmogrifikation", "Transmogrification", "Transfiguración", "Transmogrificação", "Trasmogrificazione", "Трансмогрификация", "형상변환", "幻化", "塑形")
add("Barber", "Barbier", "Salon de coiffure", "Barbería", "Barbearia", "Barbiere", "Парикмахерская", "미용실", "理发店", "理髮店")
add("Reforging", "Umschmieden", "Retouche", "Reforja", "Reforja", "Riforgiatura", "Перековка", "재연마", "重铸", "重鑄")
add("WoW Token", "WoW-Marke", "Jeton WoW", "Ficha de WoW", "Ficha de WoW", "Gettone WoW", "Жетон WoW", "WoW 토큰", "时光徽章", "魔獸代幣")
add("Crafting orders", "Handwerksaufträge", "Commandes d'artisanat", "Pedidos de fabricación", "Pedidos de criação", "Ordini di creazione", "Заказы ремесленникам", "제작 주문", "制造订单", "製作訂單")
add("vendor", "Händler", "marchand", "vendedor", "vendedor", "mercante", "торговец", "상인", "商人", "商人")
add("AH", "AH", "HV", "subasta", "leilão", "asta", "аукцион", "경매장", "拍卖行", "拍賣場")
add("coin", "Münzen", "pièces", "monedas", "moedas", "monete", "монеты", "금화", "金币", "金幣")
add("reward", "Belohnung", "récompense", "recompensa", "recompensa", "ricompensa", "награда", "보상", "奖励", "獎勵")
add("mail", "Post", "courrier", "correo", "correio", "posta", "почта", "우편", "邮件", "郵件")
add("trade", "Handel", "échange", "intercambio", "negociação", "scambio", "обмен", "거래", "交易", "交易")
add("other", "Sonstiges", "autre", "otro", "outro", "altro", "прочее", "기타", "其他", "其他")
add("deposits back", "Anzahlungen zurück", "dépôts rendus", "depósitos devueltos", "depósitos devolvidos", "depositi restituiti", "возврат залогов", "보증금 반환", "保证金退还", "保證金退還")
add("AH refunds", "AH-Erstattungen", "remboursements HV", "reembolsos de subasta", "reembolsos do leilão", "rimborsi d'asta", "возвраты с аукциона", "경매장 환불", "拍卖行退款", "拍賣場退款")
add("crafting orders", "Handwerksaufträge", "commandes d'artisanat", "pedidos de fabricación", "pedidos de criação", "ordini di creazione", "заказы ремесленникам", "제작 주문", "制造订单", "製作訂單")
add("crafting order refunds", "Auftragserstattungen", "remboursements de commandes", "reembolsos de pedidos", "reembolsos de pedidos", "rimborsi degli ordini", "возвраты за заказы", "제작 주문 환불", "制造订单退款", "製作訂單退款")
add("looted coin", "erbeutetes Geld", "argent ramassé", "monedas del botín", "moedas saqueadas", "monete del bottino", "добытые деньги", "획득한 금화", "拾取的金币", "拾取的金幣")
add("quest reward", "Questbelohnung", "récompense de quête", "recompensa de misión", "recompensa de missão", "ricompensa della missione", "награда за задание", "퀘스트 보상", "任务奖励", "任務獎勵")
add("Warband bank", "Kriegsmeutenbank", "Banque de bataillon", "Banco de la banda guerrera", "Banco do Bando de Guerra", "Banca della brigata", "Банк отряда", "전투부대 은행", "战团银行", "戰隊銀行")
add("Guild bank", "Gildenbank", "Banque de guilde", "Banco de hermandad", "Banco da guilda", "Banca di gilda", "Банк гильдии", "길드 은행", "公会银行", "公會銀行")
add("{n} unsold ~{value}", "{n} unverkauft ~{value}", "invendus : {n} ~{value}", "sin vender: {n} ~{value}", "não vendidos: {n} ~{value}", "invenduti: {n} ~{value}", "не продано: {n} ~{value}", "미판매 {n}개 ~{value}", "未售出 {n} 件 ~{value}", "未售出 {n} 件 ~{value}")
add("{n} unsold", "{n} unverkauft", "invendus : {n}", "sin vender: {n}", "não vendidos: {n}", "invenduti: {n}", "не продано: {n}", "미판매 {n}개", "未售出 {n} 件", "未售出 {n} 件")
add("{origin} (some est.)", "{origin} (teils geschätzt)", "{origin} (estimation partielle)", "{origin} (estimación parcial)", "{origin} (estimativa parcial)", "{origin} (stima parziale)", "{origin} (частичная оценка)", "{origin} (일부 추정)", "{origin}（部分估算）", "{origin}（部分估算）")
add("{origin} (est.)", "{origin} (geschätzt)", "{origin} (estim.)", "{origin} (est.)", "{origin} (est.)", "{origin} (stima)", "{origin} (оценка)", "{origin} (추정)", "{origin}（估算）", "{origin}（估算）")
add("{channel} {money}", "{channel} {money}", "{channel} {money}", "{channel} {money}", "{channel} {money}", "{channel} {money}", "{channel} {money}", "{channel} {money}", "{channel} {money}", "{channel} {money}")
add("({text})", "({text})", "({text})", "({text})", "({text})", "({text})", "({text})", "({text})", "（{text}）", "（{text}）")
add(", ", ", ", ", ", ", ", ", ", ", ", ", ", ", ", "、", "、")
add("{unsold} ({n} unpriced)", "{unsold} ({n} ohne Preis)", "{unsold} ({n} sans prix)", "{unsold} ({n} sin precio)", "{unsold} ({n} sem preço)", "{unsold} ({n} senza prezzo)", "{unsold} (без цены: {n})", "{unsold} (가격 없음 {n}개)", "{unsold}（{n} 件无价格）", "{unsold}（{n} 件無價格）")
add(" · ", " · ", " · ", " · ", " · ", " · ", " · ", " · ", " · ", " · ")
add("each: sold {sold} · cost ~{cost} · profit {profit}", "je Stück: verkauft {sold} · Kosten ~{cost} · Gewinn {profit}", "à l'unité : vendu {sold} · coût ~{cost} · bénéfice {profit}", "por unidad: vendido {sold} · coste ~{cost} · beneficio {profit}", "por unidade: vendido {sold} · custo ~{cost} · lucro {profit}", "per unità: venduto {sold} · costo ~{cost} · profitto {profit}", "за шт.: продано за {sold} · стоимость ~{cost} · прибыль {profit}", "개당: 판매 {sold} · 비용 ~{cost} · 이익 {profit}", "每件：售价 {sold} · 成本 ~{cost} · 利润 {profit}", "每件：售價 {sold} · 成本 ~{cost} · 利潤 {profit}")
add("each: sold {sold} · cost {cost} · profit {profit}", "je Stück: verkauft {sold} · Kosten {cost} · Gewinn {profit}", "à l'unité : vendu {sold} · coût {cost} · bénéfice {profit}", "por unidad: vendido {sold} · coste {cost} · beneficio {profit}", "por unidade: vendido {sold} · custo {cost} · lucro {profit}", "per unità: venduto {sold} · costo {cost} · profitto {profit}", "за шт.: продано за {sold} · стоимость {cost} · прибыль {profit}", "개당: 판매 {sold} · 비용 {cost} · 이익 {profit}", "每件：售价 {sold} · 成本 {cost} · 利润 {profit}", "每件：售價 {sold} · 成本 {cost} · 利潤 {profit}")
add("cost unknown for {n}", "Kosten für {n} unbekannt", "coût inconnu pour {n}", "coste desconocido para {n}", "custo desconhecido para {n}", "costo sconosciuto per {n}", "стоимость неизвестна для {n} шт.", "{n}개는 비용 알 수 없음", "{n} 件成本未知", "{n} 件成本未知")
add("bought", "gekauft", "acheté", "comprado", "comprado", "comprato", "куплено", "구매", "购买", "購買")
add("crafted", "hergestellt", "fabriqué", "fabricado", "criado", "creato", "изготовлено", "제작", "制造", "製作")
add("free", "kostenlos", "gratuit", "gratis", "grátis", "gratis", "бесплатно", "무료", "免费", "免費")
add("~market", "~Marktpreis", "~prix du marché", "~precio de mercado", "~preço de mercado", "~prezzo di mercato", "~рыночная цена", "~시세", "~市价", "~市價")
add("unpriced", "ohne Preis", "sans prix", "sin precio", "sem preço", "senza prezzo", "без цены", "가격 없음", "无价格", "無價格")
add("mixed", "gemischt", "mixte", "mixto", "misto", "misto", "смешанно", "혼합", "混合", "混合")
add("{price} ×{n}", "{price} ×{n}", "{price} ×{n}", "{price} ×{n}", "{price} ×{n}", "{price} ×{n}", "{price} ×{n}", "{price} ×{n}", "{price} ×{n}", "{price} ×{n}")
add("Sold for: {list}", "Verkauft für: {list}", "Vendu pour : {list}", "Vendido por: {list}", "Vendido por: {list}", "Venduto a: {list}", "Продано за: {list}", "판매 가격: {list}", "售价：{list}", "售價：{list}")
add("made {n}", "{n} hergestellt", "{n} fabriqués", "{n} fabricados", "{n} criados", "{n} creati", "изготовлено: {n}", "{n}개 제작", "制造 {n} 个", "製作 {n} 個")
add("along with {n} other item", "dazu {n} weiterer Gegenstand", "avec {n} autre objet", "junto a {n} objeto más", "junto com {n} outro item", "insieme a {n} altro oggetto", "и ещё {n} предмет", "다른 아이템 {n}개와 함께", "以及另外 {n} 种物品", "以及另外 {n} 種物品")
add("along with {n} other items", "dazu {n} weitere Gegenstände", "avec {n} autres objets", "junto a {n} objetos más", "junto com {n} outros itens", "insieme ad altri {n} oggetti", "и ещё предметов: {n}", "다른 아이템 {n}개와 함께", "以及另外 {n} 种物品", "以及另外 {n} 種物品")
add("One craft ({about}) used:", "Eine Herstellung ({about}) verbrauchte:", "Une fabrication ({about}) a utilisé :", "Una fabricación ({about}) usó:", "Uma criação ({about}) usou:", "Una creazione ({about}) ha usato:", "Одно изготовление ({about}) потребовало:", "제작 1회({about})에 사용한 재료:", "一次制造（{about}）消耗：", "一次製作（{about}）消耗：")
add("One craft used:", "Eine Herstellung verbrauchte:", "Une fabrication a utilisé :", "Una fabricación usó:", "Uma criação usou:", "Una creazione ha usato:", "Одно изготовление потребовало:", "제작 1회에 사용한 재료:", "一次制造消耗：", "一次製作消耗：")
add("{n}× {item} {price} each ({how})", "{n}× {item} je {price} ({how})", "{n}× {item} {price} l'unité ({how})", "{n}× {item} a {price} cada uno ({how})", "{n}× {item} {price} cada ({how})", "{n}× {item} {price} ciascuno ({how})", "{n}× {item} по {price} ({how})", "{n}× {item} 개당 {price} ({how})", "{n}× {item} 每个 {price}（{how}）", "{n}× {item} 每個 {price}（{how}）")
add("Cost each ~{cost} · profit {profit} each, {total} total", "Kosten je Stück ~{cost} · Gewinn je Stück {profit}, gesamt {total}", "Coût à l'unité ~{cost} · bénéfice à l'unité {profit}, {total} au total", "Coste por unidad ~{cost} · beneficio por unidad {profit}, {total} en total", "Custo por unidade ~{cost} · lucro por unidade {profit}, {total} no total", "Costo per unità ~{cost} · profitto per unità {profit}, {total} in totale", "Стоимость за шт. ~{cost} · прибыль за шт. {profit}, всего {total}", "개당 비용 ~{cost} · 개당 이익 {profit}, 총 {total}", "每件成本 ~{cost} · 每件利润 {profit}，共 {total}", "每件成本 ~{cost} · 每件利潤 {profit}，共 {total}")
add("Cost each {cost} · profit {profit} each, {total} total", "Kosten je Stück {cost} · Gewinn je Stück {profit}, gesamt {total}", "Coût à l'unité {cost} · bénéfice à l'unité {profit}, {total} au total", "Coste por unidad {cost} · beneficio por unidad {profit}, {total} en total", "Custo por unidade {cost} · lucro por unidade {profit}, {total} no total", "Costo per unità {cost} · profitto per unità {profit}, {total} in totale", "Стоимость за шт. {cost} · прибыль за шт. {profit}, всего {total}", "개당 비용 {cost} · 개당 이익 {profit}, 총 {total}", "每件成本 {cost} · 每件利润 {profit}，共 {total}", "每件成本 {cost} · 每件利潤 {profit}，共 {total}")
add("Still listed: {n} at {low} to {high}", "Noch eingestellt: {n} zu {low} bis {high}", "Encore en vente : {n} de {low} à {high}", "Aún en venta: {n} de {low} a {high}", "Ainda à venda: {n} de {low} a {high}", "Ancora in vendita: {n} da {low} a {high}", "Ещё выставлено: {n}, от {low} до {high}", "아직 등록 중: {n}개, {low}~{high}", "上架中：{n} 件，{low} 至 {high}", "上架中：{n} 件，{low} 至 {high}")
add("Still listed: {n} at {low}", "Noch eingestellt: {n} zu {low}", "Encore en vente : {n} à {low}", "Aún en venta: {n} a {low}", "Ainda à venda: {n} a {low}", "Ancora in vendita: {n} a {low}", "Ещё выставлено: {n} по {low}", "아직 등록 중: {n}개, {low}", "上架中：{n} 件，{low}", "上架中：{n} 件，{low}")
add("(no detail)", "(keine Angaben)", "(aucun détail)", "(sin detalles)", "(sem detalhes)", "(nessun dettaglio)", "(нет подробностей)", "(세부 정보 없음)", "（无详情）", "（無詳情）")
add("×{n} · each {price}", "×{n} · je {price}", "×{n} · {price} l'unité", "×{n} · {price} cada uno", "×{n} · {price} cada", "×{n} · {price} ciascuno", "×{n} · по {price}", "×{n} · 개당 {price}", "×{n} · 每个 {price}", "×{n} · 每個 {price}")
add("×{n}", "×{n}", "×{n}", "×{n}", "×{n}", "×{n}", "×{n}", "×{n}", "×{n}", "×{n}")
add("{n}m", "{n} Min.", "{n} min", "{n} min", "{n} min", "{n} min", "{n} мин", "{n}분", "{n}分钟", "{n}分鐘")
add("{h}h {m}m", "{h} Std. {m} Min.", "{h} h {m} min", "{h} h {m} min", "{h} h {m} min", "{h} h {m} min", "{h} ч {m} мин", "{h}시간 {m}분", "{h}小时{m}分钟", "{h}小時{m}分鐘")
add("Active {time}", "Aktiv {time}", "Temps actif {time}", "Tiempo activo {time}", "Tempo ativo {time}", "Tempo attivo {time}", "Активно: {time}", "활동 시간 {time}", "活跃时间 {time}", "活躍時間 {time}")
add("Cash in {cash}", "Eingang {cash}", "Encaissé {cash}", "Ingresado {cash}", "Entrada {cash}", "Incassato {cash}", "Приход: {cash}", "현금 유입 {cash}", "现金流入 {cash}", "現金流入 {cash}")
add("Cash net {net}", "Netto {net}", "Solde net {net}", "Saldo neto {net}", "Saldo líquido {net}", "Saldo netto {net}", "Баланс: {net}", "순수익 {net}", "净收入 {net}", "淨收入 {net}")
add("{rate} / hour", "{rate} / Std.", "{rate} / h", "{rate} / hora", "{rate} / hora", "{rate} / ora", "{rate} / ч", "시간당 {rate}", "每小时 {rate}", "每小時 {rate}")
add("Transfers: in {tin} / out {tout}", "Transfers: erhalten {tin} / gesendet {tout}", "Transferts : reçu {tin} / envoyé {tout}", "Transferencias: recibido {tin} / enviado {tout}", "Transferências: recebido {tin} / enviado {tout}", "Trasferimenti: ricevuto {tin} / inviato {tout}", "Переводы: приход {tin} / расход {tout}", "이체: 받음 {tin} / 보냄 {tout}", "转账：转入 {tin} / 转出 {tout}", "轉帳：轉入 {tin} / 轉出 {tout}")
add("{where} in {tin} / out {tout}", "{where}: erhalten {tin} / gesendet {tout}", "{where} : reçu {tin} / envoyé {tout}", "{where}: recibido {tin} / enviado {tout}", "{where}: recebido {tin} / enviado {tout}", "{where}: ricevuto {tin} / inviato {tout}", "{where}: приход {tin} / расход {tout}", "{where}: 받음 {tin} / 보냄 {tout}", "{where}：转入 {tin} / 转出 {tout}", "{where}：轉入 {tin} / 轉出 {tout}")
add("Started", "Beginn", "Début", "Inicio", "Início", "Inizio", "Начало", "시작", "开始", "開始")
add("Length", "Dauer", "Durée", "Duración", "Duração", "Durata", "Время", "시간", "时长", "時長")
add("Earned", "Verdient", "Gagné", "Ganado", "Ganho", "Guadagnato", "Заработано", "수입", "收入", "收入")
add("Cash net", "Netto", "Solde net", "Saldo neto", "Saldo líquido", "Saldo netto", "Баланс", "순수익", "净收入", "淨收入")
add("Per hour", "Pro Stunde", "Par heure", "Por hora", "Por hora", "All'ora", "В час", "시간당", "每小时", "每小時")
add("{price}/h", "{price}/Std.", "{price}/h", "{price}/h", "{price}/h", "{price}/h", "{price}/ч", "시간당 {price}", "{price}/小时", "{price}/小時")
add("Transfers in {tin} / out {tout}", "Transfers: erhalten {tin} / gesendet {tout}", "Transferts : reçu {tin} / envoyé {tout}", "Transferencias: recibido {tin} / enviado {tout}", "Transferências: recebido {tin} / enviado {tout}", "Trasferimenti: ricevuto {tin} / inviato {tout}", "Переводы: приход {tin} / расход {tout}", "이체: 받음 {tin} / 보냄 {tout}", "转账：转入 {tin} / 转出 {tout}", "轉帳：轉入 {tin} / 轉出 {tout}")
add("Unsold ~{value}", "Unverkauft ~{value}", "Invendus ~{value}", "Sin vender ~{value}", "Não vendidos ~{value}", "Invenduti ~{value}", "Не продано ~{value}", "미판매 ~{value}", "未售出 ~{value}", "未售出 ~{value}")
add("Session", "Sitzung", "Session", "Sesión", "Sessão", "Sessione", "Сеанс", "세션", "本次", "本次")
add("Today", "Heute", "Aujourd'hui", "Hoy", "Hoje", "Oggi", "Сегодня", "오늘", "今天", "今天")
add("Week", "Woche", "Semaine", "Semana", "Semana", "Settimana", "Неделя", "주간", "一周", "一週")
add("All time", "Gesamt", "Tout", "Todo", "Tudo", "Tutto", "Всё время", "전체", "全部", "全部")
add("Spent", "Ausgegeben", "Dépensé", "Gastado", "Gasto", "Speso", "Потрачено", "지출", "支出", "支出")
add("History", "Verlauf", "Historique", "Historial", "Histórico", "Cronologia", "История", "기록", "历史", "歷史")
add("This character", "Dieser Charakter", "Ce personnage", "Este personaje", "Este personagem", "Questo personaggio", "Этот персонаж", "현재 캐릭터", "当前角色", "目前角色")
add("All characters", "Alle Charaktere", "Tous les personnages", "Todos los personajes", "Todos os personagens", "Tutti i personaggi", "Все персонажи", "모든 캐릭터", "所有角色", "所有角色")
add("Click to inspect the full session.", "Klicken, um die ganze Sitzung anzusehen.", "Cliquez pour voir toute la session.", "Haz clic para ver la sesión completa.", "Clique para ver a sessão completa.", "Clicca per vedere la sessione completa.", "Нажмите, чтобы открыть весь сеанс.", "클릭하면 세션 전체를 볼 수 있습니다.", "点击查看这次游戏的完整明细。", "點擊查看這次遊戲的完整明細。")
add("({pct}% of spent)", "({pct}% der Ausgaben)", "({pct} % des dépenses)", "({pct}% del gasto)", "({pct}% dos gastos)", "({pct}% della spesa)", "({pct}% расходов)", "(지출의 {pct}% 차지)", "（{pct}% 的支出）", "（{pct}% 的支出）")
add("({pct}% of earned)", "({pct}% der Einnahmen)", "({pct} % des gains)", "({pct}% de lo ganado)", "({pct}% dos ganhos)", "({pct}% del guadagno)", "({pct}% заработка)", "(수입의 {pct}% 차지)", "（{pct}% 的收入）", "（{pct}% 的收入）")
add("Click to hide the items.", "Klicken, um die Gegenstände auszublenden.", "Cliquez pour masquer les objets.", "Haz clic para ocultar los objetos.", "Clique para ocultar os itens.", "Clicca per nascondere gli oggetti.", "Нажмите, чтобы скрыть предметы.", "클릭하면 아이템을 숨깁니다.", "点击隐藏物品。", "點擊隱藏物品。")
add("Click to show the items.", "Klicken, um die Gegenstände anzuzeigen.", "Cliquez pour afficher les objets.", "Haz clic para mostrar los objetos.", "Clique para mostrar os itens.", "Clicca per mostrare gli oggetti.", "Нажмите, чтобы показать предметы.", "클릭하면 아이템을 표시합니다.", "点击显示物品。", "點擊顯示物品。")
add("{n} sold", "{n} verkauft", "vendus : {n}", "vendidos: {n}", "vendidos: {n}", "venduti: {n}", "продано: {n}", "{n}개 판매", "已售 {n}", "已售 {n}")
add("{n} held", "{n} im Besitz", "en stock : {n}", "en posesión: {n}", "em estoque: {n}", "posseduti: {n}", "в наличии: {n}", "{n}개 보유", "持有 {n}", "持有 {n}")
add("{n} listed", "{n} eingestellt", "en vente : {n}", "en venta: {n}", "à venda: {n}", "in vendita: {n}", "выставлено: {n}", "{n}개 등록", "上架 {n}", "上架 {n}")
add("Unknown zone", "Unbekanntes Gebiet", "Zone inconnue", "Zona desconocida", "Zona desconhecida", "Zona sconosciuta", "Неизвестная зона", "알 수 없는 지역", "未知区域", "未知區域")
add("Settings", "Einstellungen", "Paramètres", "Ajustes", "Configurações", "Impostazioni", "Настройки", "설정", "设置", "設定")
add("Run name", "Name", "Nom", "Nombre", "Nome", "Nome", "Название", "이름", "名称", "名稱")
add("Save name", "Name speichern", "Enregistrer", "Guardar nombre", "Salvar nome", "Salva nome", "Сохранить", "이름 저장", "保存名称", "儲存名稱")
add("< Back", "< Zurück", "< Retour", "< Volver", "< Voltar", "< Indietro", "< Назад", "< 뒤로", "< 返回", "< 返回")
add("EARNED", "VERDIENT", "GAGNÉ", "GANADO", "GANHO", "GUADAGNATO", "ЗАРАБОТАНО", "수입", "收入", "收入")
add("SPENT", "AUSGEGEBEN", "DÉPENSÉ", "GASTADO", "GASTO", "SPESO", "ПОТРАЧЕНО", "지출", "支出", "支出")
add("CASH NET", "NETTO", "SOLDE NET", "SALDO NETO", "SALDO LÍQUIDO", "SALDO NETTO", "БАЛАНС", "순수익", "净收入", "淨收入")
add("PER HOUR", "PRO STUNDE", "PAR HEURE", "POR HORA", "POR HORA", "ALL'ORA", "В ЧАС", "시간당", "每小时", "每小時")
add("Report a problem", "Problem melden", "Signaler un problème", "Informar de un problema", "Relatar um problema", "Segnala un problema", "Сообщить о проблеме", "문제 신고", "报告问题", "回報問題")
add("%b %d %H:%M", "%d. %b %H:%M", "%d %b %H:%M", "%d %b %H:%M", "%d %b %H:%M", "%d %b %H:%M", "%d %b %H:%M", "%b %d일 %H:%M", "%b%d日 %H:%M", "%b%d日 %H:%M")
add("Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}")
add("n/a", "k. A.", "n/d", "n/d", "n/d", "n/d", "н/д", "없음", "无", "無")
add("Older shared days appear only under All characters.", "Ältere Tage mehrerer Charaktere erscheinen nur unter „Alle Charaktere“.", "Les jours anciens regroupant plusieurs personnages n'apparaissent que dans « Tous les personnages ».", "Los días antiguos con varios personajes solo aparecen en «Todos los personajes».", "Dias antigos com vários personagens só aparecem em “Todos os personagens”.", "I giorni passati con più personaggi compaiono solo in «Tutti i personaggi».", "Старые дни с несколькими персонажами видны только в режиме «Все персонажи».", "여러 캐릭터가 합쳐진 이전 날짜는 '모든 캐릭터'에서만 표시됩니다.", "多个角色合并的较早日期只在“所有角色”中显示。", "多個角色合併的較早日期只在「所有角色」中顯示。")
add("Nothing spent.", "Nichts ausgegeben.", "Aucune dépense.", "No has gastado nada.", "Nada gasto.", "Nessuna spesa.", "Расходов нет.", "지출이 없습니다.", "没有支出。", "沒有支出。")
add("No sessions yet.", "Noch keine Sitzungen.", "Aucune session pour l'instant.", "Aún no hay sesiones.", "Nenhuma sessão ainda.", "Ancora nessuna sessione.", "Сеансов пока нет.", "아직 세션이 없습니다.", "暂无游戏记录。", "暫無遊戲紀錄。")
add("Nothing earned yet.", "Noch nichts verdient.", "Aucun gain pour l'instant.", "Aún no has ganado nada.", "Nada ganho ainda.", "Ancora nessun guadagno.", "Пока ничего не заработано.", "아직 수입이 없습니다.", "暂无收入。", "暫無收入。")
add("Best: {origin}", "Beste Quelle: {origin}", "Meilleure source : {origin}", "Mejor fuente: {origin}", "Melhor fonte: {origin}", "Fonte migliore: {origin}", "Лучший источник: {origin}", "최고 수입원: {origin}", "最佳来源：{origin}", "最佳來源：{origin}")
add("Unsold (est.)", "Unverkauft (geschätzt)", "Invendus (estim.)", "Sin vender (est.)", "Não vendidos (est.)", "Invenduti (stima)", "Не продано (оценка)", "미판매 (추정)", "未售出（估算）", "未售出（估算）")
add("This session", "Diese Sitzung", "Cette session", "Esta sesión", "Esta sessão", "Questa sessione", "Этот сеанс", "이번 세션", "本次游戏", "本次遊戲")
add("Click to open or close the window. Right-click for settings.", "Klicken, um das Fenster zu öffnen oder zu schließen. Rechtsklick für Einstellungen.", "Cliquez pour ouvrir ou fermer la fenêtre. Clic droit pour les paramètres.", "Haz clic para abrir o cerrar la ventana. Clic derecho para los ajustes.", "Clique para abrir ou fechar a janela. Clique com o botão direito para as configurações.", "Clicca per aprire o chiudere la finestra. Clic destro per le impostazioni.", "Нажмите, чтобы открыть или закрыть окно. Правый клик — настройки.", "클릭하면 창을 열거나 닫습니다. 오른쪽 클릭하면 설정을 엽니다.", "点击打开或关闭窗口。右键点击打开设置。", "點擊開啟或關閉視窗。右鍵點擊開啟設定。")
add("Click to open or close the window.", "Klicken, um das Fenster zu öffnen oder zu schließen.", "Cliquez pour ouvrir ou fermer la fenêtre.", "Haz clic para abrir o cerrar la ventana.", "Clique para abrir ou fechar a janela.", "Clicca per aprire o chiudere la finestra.", "Нажмите, чтобы открыть или закрыть окно.", "클릭하면 창을 열거나 닫습니다.", "点击打开或关闭窗口。", "點擊開啟或關閉視窗。")

Locale.Use(GetLocale and GetLocale())
