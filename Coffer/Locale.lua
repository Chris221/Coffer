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
local duplicates = {}
local repeated = {}
local code = nil

-- English, German, French, Spanish, Portuguese, Italian, Russian, Korean, Simplified and Traditional Chinese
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
add("Pickpocketing", "Taschendiebstahl", "Vol à la tire", "Carterismo", "Furto de carteiras", "Borseggio", "Обшаривание карманов", "훔치기", "偷窃", "偷竊")
add("Lockboxes", "Schließkassetten", "Coffrets verrouillés", "Arcones", "Cofres", "Scrigni", "Сейфы", "금고", "上锁的箱子", "上鎖的箱子")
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
add("Vendor purchases", "Händlerkäufe", "Achats aux marchands", "Compras a vendedores", "Compras de comerciantes", "Acquisti dai mercanti", "Покупки у торговцев", "상인 구매", "商人购买", "商人購買")
add("Repairs", "Reparaturen", "Réparations", "Reparaciones", "Reparos", "Riparazioni", "Ремонт", "수리", "修理", "修理")
add("AH deposits", "AH-Anzahlungen", "Dépôts HV", "Depósitos de subasta", "Depósitos do leilão", "Depositi d'asta", "Залоги аукциона", "경매장 보증금", "拍卖行保证金", "拍賣場保證金")
add("AH purchases", "AH-Käufe", "Achats HV", "Compras en subasta", "Compras no leilão", "Acquisti all'asta", "Покупки на аукционе", "경매장 구매", "拍卖行购买", "拍賣場購買")
add("Postage", "Porto", "Frais de port", "Franqueo", "Postagem", "Affrancatura", "Почтовые расходы", "우편 요금", "邮资", "郵資")
add("COD paid", "Bezahlte Nachnahmen", "Contre-remboursements payés", "Contra reembolso pagado", "Cobrança na entrega paga", "Contrassegni pagati", "Наложенные платежи", "대금 청구 지불", "付款取信", "貨到付款")
add("Training", "Ausbildung", "Entraînement", "Entrenamiento", "Treinamento", "Addestramento", "Обучение", "훈련", "训练", "訓練")
add("Flights", "Flüge", "Vols", "Vuelos", "Voos", "Voli", "Полёты", "비행", "飞行", "飛行")
add("Other", "Sonstiges", "Autre", "Otros", "Outros", "Altro", "Прочее", "기타", "其他", "其他")
add("Transmog", "Transmogrifikation", "Transmogrification", "Transfiguración", "Transmogrificação", "Trasmogrificazione", "Трансмогрификация", "형상변환", "幻化", "塑形")
add("Barber", "Barbier", "Salon de coiffure", "Peluquería", "Barbearia", "Barbiere", "Цирюльня", "미용실", "理发店", "美容沙龍")
add("Reforging", "Umschmieden", "Retouche", "Reforja", "Reforja", "Riforgiatura", "Перековка", "재연마", "重铸", "重鑄")
add("WoW Token", "WoW-Marke", "Jeton WoW", "Ficha de WoW", "Ficha de WoW", "Gettone WoW", "Жетон WoW", "WoW 토큰", "时光徽章", "魔獸代幣")
add("Crafting orders", "Handwerksaufträge", "Commandes d'artisanat", "Pedidos de fabricación", "Pedidos de criação", "Ordini di creazione", "Заказы ремесленникам", "제작 주문", "制造订单", "製作訂單")
add("Quest costs", "Questkosten", "Coûts de quête", "Costes de misiones", "Custos de missões", "Costi delle missioni", "Расходы на задания", "퀘스트 비용", "任务花费", "任務花費")
add("Bank slots", "Bankplätze", "Emplacements de banque", "Espacios del banco", "Espaços do banco", "Spazi della banca", "Ячейки банка", "은행 칸", "银行栏位", "銀行欄位")
add("vendor", "Händler", "marchand", "vendedor", "comerciante", "mercante", "торговец", "상인", "商人", "商人")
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
add(" · ", " · ", " · ", " · ", " · ", " · ", " • ", " · ", " · ", " · ")
add("each: sold {sold} · cost ~{cost} · profit {profit}", "je Stück: verkauft {sold} · Kosten ~{cost} · Gewinn {profit}", "à l'unité : vendu {sold} · coût ~{cost} · bénéfice {profit}", "por unidad: vendido {sold} · coste ~{cost} · beneficio {profit}", "por unidade: vendido {sold} · custo ~{cost} · lucro {profit}", "per unità: venduto {sold} · costo ~{cost} · profitto {profit}", "за шт.: продано за {sold} • стоимость ~{cost} • прибыль {profit}", "개당: 판매 {sold} · 비용 ~{cost} · 이익 {profit}", "每件：售价 {sold} · 成本 ~{cost} · 利润 {profit}", "每件：售價 {sold} · 成本 ~{cost} · 利潤 {profit}")
add("each: sold {sold} · cost {cost} · profit {profit}", "je Stück: verkauft {sold} · Kosten {cost} · Gewinn {profit}", "à l'unité : vendu {sold} · coût {cost} · bénéfice {profit}", "por unidad: vendido {sold} · coste {cost} · beneficio {profit}", "por unidade: vendido {sold} · custo {cost} · lucro {profit}", "per unità: venduto {sold} · costo {cost} · profitto {profit}", "за шт.: продано за {sold} • стоимость {cost} • прибыль {profit}", "개당: 판매 {sold} · 비용 {cost} · 이익 {profit}", "每件：售价 {sold} · 成本 {cost} · 利润 {profit}", "每件：售價 {sold} · 成本 {cost} · 利潤 {profit}")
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
add("Cost each ~{cost} · profit {profit} each, {total} total", "Kosten je Stück ~{cost} · Gewinn je Stück {profit}, gesamt {total}", "Coût à l'unité ~{cost} · bénéfice à l'unité {profit}, {total} au total", "Coste por unidad ~{cost} · beneficio por unidad {profit}, {total} en total", "Custo por unidade ~{cost} · lucro por unidade {profit}, {total} no total", "Costo per unità ~{cost} · profitto per unità {profit}, {total} in totale", "Стоимость за шт. ~{cost} • прибыль за шт. {profit}, всего {total}", "개당 비용 ~{cost} · 개당 이익 {profit}, 총 {total}", "每件成本 ~{cost} · 每件利润 {profit}，共 {total}", "每件成本 ~{cost} · 每件利潤 {profit}，共 {total}")
add("Cost each {cost} · profit {profit} each, {total} total", "Kosten je Stück {cost} · Gewinn je Stück {profit}, gesamt {total}", "Coût à l'unité {cost} · bénéfice à l'unité {profit}, {total} au total", "Coste por unidad {cost} · beneficio por unidad {profit}, {total} en total", "Custo por unidade {cost} · lucro por unidade {profit}, {total} no total", "Costo per unità {cost} · profitto per unità {profit}, {total} in totale", "Стоимость за шт. {cost} • прибыль за шт. {profit}, всего {total}", "개당 비용 {cost} · 개당 이익 {profit}, 총 {total}", "每件成本 {cost} · 每件利润 {profit}，共 {total}", "每件成本 {cost} · 每件利潤 {profit}，共 {total}")
add("Still listed: {n} at {low} to {high}", "Noch eingestellt: {n} zu {low} bis {high}", "Encore en vente : {n} de {low} à {high}", "Aún en venta: {n} de {low} a {high}", "Ainda à venda: {n} de {low} a {high}", "Ancora in vendita: {n} da {low} a {high}", "Ещё выставлено: {n}, от {low} до {high}", "아직 등록 중: {n}개, {low}~{high}", "上架中：{n} 件，{low} 至 {high}", "上架中：{n} 件，{low} 至 {high}")
add("Still listed: {n} at {low}", "Noch eingestellt: {n} zu {low}", "Encore en vente : {n} à {low}", "Aún en venta: {n} a {low}", "Ainda à venda: {n} a {low}", "Ancora in vendita: {n} a {low}", "Ещё выставлено: {n} по {low}", "아직 등록 중: {n}개, {low}", "上架中：{n} 件，{low}", "上架中：{n} 件，{low}")
add("(no detail)", "(keine Angaben)", "(aucun détail)", "(sin detalles)", "(sem detalhes)", "(nessun dettaglio)", "(нет подробностей)", "(세부 정보 없음)", "（无详情）", "（無詳情）")
add("×{n} · each {price}", "×{n} · je {price}", "×{n} · {price} l'unité", "×{n} · {price} cada uno", "×{n} · {price} cada", "×{n} · {price} ciascuno", "×{n} • по {price}", "×{n} · 개당 {price}", "×{n} · 每个 {price}", "×{n} · 每個 {price}")
add("×{n}", "×{n}", "×{n}", "×{n}", "×{n}", "×{n}", "×{n}", "×{n}", "×{n}", "×{n}")
add("{n}m", "{n} Min.", "{n} min", "{n} min", "{n} min", "{n} min", "{n} мин", "{n}분", "{n}分钟", "{n}分鐘")
add("{h}h {m}m", "{h} Std. {m} Min.", "{h} h {m} min", "{h} h {m} min", "{h} h {m} min", "{h} h {m} min", "{h} ч {m} мин", "{h}시간 {m}분", "{h}小时{m}分钟", "{h}小時{m}分鐘")
add("Active {time}", "Aktiv {time}", "Actif {time}", "Activo {time}", "Ativo {time}", "Attivo {time}", "В игре: {time}", "활동 시간 {time}", "活跃时间 {time}", "活躍時間 {time}")
add("Cash in {cash}", "Eingang {cash}", "Encaissé {cash}", "Cobrado {cash}", "Entrada {cash}", "Incassato {cash}", "Приход: {cash}", "현금 유입 {cash}", "现金流入 {cash}", "現金流入 {cash}")
add("Cash net {net}", "Netto {net}", "Solde net {net}", "Saldo neto {net}", "Saldo líquido {net}", "Saldo netto {net}", "Итог: {net}", "순수익 {net}", "净收入 {net}", "淨收入 {net}")
add("{rate} / hour", "{rate} / Std.", "{rate} / h", "{rate} / hora", "{rate} / hora", "{rate} / ora", "{rate} / ч", "시간당 {rate}", "每小时 {rate}", "每小時 {rate}")
add("Transfers: in {tin} / out {tout}", "Transfers: ein {tin} / aus {tout}", "Transf. : entrée {tin} / sortie {tout}", "Transf.: entrada {tin} / salida {tout}", "Transf.: entrada {tin} / saída {tout}", "Trasf.: entrata {tin} / uscita {tout}", "Переводы: приход {tin} / расход {tout}", "이체: 받음 {tin} / 보냄 {tout}", "转账：转入 {tin} / 转出 {tout}", "轉帳：轉入 {tin} / 轉出 {tout}")
add("{where} in {tin} / out {tout}", "{where}: ein {tin} / aus {tout}", "{where} : entrée {tin} / sortie {tout}", "{where}: entrada {tin} / salida {tout}", "{where}: entrada {tin} / saída {tout}", "{where}: entrata {tin} / uscita {tout}", "{where}: приход {tin} / расход {tout}", "{where}: 받음 {tin} / 보냄 {tout}", "{where}：转入 {tin} / 转出 {tout}", "{where}：轉入 {tin} / 轉出 {tout}")
add("Started", "Beginn", "Début", "Inicio", "Início", "Inizio", "Начало", "시작", "开始", "開始")
add("Length", "Dauer", "Durée", "Duración", "Duração", "Durata", "Время", "시간", "时长", "時長")
add("Earned", "Verdient", "Gagné", "Ganado", "Ganho", "Guadagnato", "Заработано", "수입", "收入", "收入")
add("Cash net", "Netto", "Solde net", "Saldo neto", "Saldo líquido", "Saldo netto", "Итог", "순수익", "净收入", "淨收入")
add("Cash in", "Eingang", "Encaissé", "Cobrado", "Entrada", "Incassato", "Приход", "현금 유입", "现金流入", "現金流入")
add("Cash in is all the gold you received. Earned can be lower: when you sell something you bought or crafted, it counts only the profit, because what it cost you is already under Spent.", "„Eingang“ ist alles Gold, das du erhalten hast. „Verdient“ kann niedriger sein: Verkaufst du etwas Gekauftes oder Hergestelltes, zählt dort nur der Gewinn, denn was es dich gekostet hat, steht schon unter „Ausgegeben“.", "« Encaissé » est tout l'or que vous avez reçu. « Gagné » peut être plus bas : quand vous vendez un objet acheté ou fabriqué, seul le bénéfice y compte, car ce qu'il vous a coûté est déjà dans « Dépensé ».", "«Cobrado» es todo el oro que has recibido. «Ganado» puede ser menor: cuando vendes algo que compraste o fabricaste, solo cuenta el beneficio, porque lo que te costó ya está en «Gastado».", "“Entrada” é todo o ouro que você recebeu. “Ganho” pode ser menor: quando você vende algo que comprou ou criou, conta só o lucro, porque o que custou já está em “Gasto”.", "«Incassato» è tutto l'oro che hai ricevuto. «Guadagnato» può essere più basso: quando vendi qualcosa che hai comprato o creato, conta solo il profitto, perché quanto ti è costato è già in «Speso».", "«Приход» — это всё полученное золото. «Заработано» может быть меньше: при продаже купленного или созданного учитывается только прибыль, ведь его стоимость уже есть в «Потрачено».", "현금 유입은 받은 골드 전체입니다. 수입은 더 적을 수 있습니다. 구매하거나 제작한 물건을 팔면 이익만 계산되는데, 들어간 비용은 이미 지출에 있기 때문입니다.", "现金流入是你收到的全部金币。收入可能更少：出售买来或制作的物品时只计利润，因为其成本已计入支出。", "現金流入是你收到的全部金幣。收入可能更少：出售買來或製作的物品時只計利潤，因為其成本已計入支出。")
add("Per hour", "Pro Stunde", "Par heure", "Por hora", "Por hora", "All'ora", "В час", "시간당", "每小时", "每小時")
add("{price}/h", "{price}/Std.", "{price}/h", "{price}/h", "{price}/h", "{price}/h", "{price}/ч", "시간당 {price}", "{price}/小时", "{price}/小時")
add("Transfers in {tin} / out {tout}", "Transfers: ein {tin} / aus {tout}", "Transf. : entrée {tin} / sortie {tout}", "Transf.: entrada {tin} / salida {tout}", "Transf.: entrada {tin} / saída {tout}", "Trasf.: entrata {tin} / uscita {tout}", "Переводы: приход {tin} / расход {tout}", "이체: 받음 {tin} / 보냄 {tout}", "转账：转入 {tin} / 转出 {tout}", "轉帳：轉入 {tin} / 轉出 {tout}")
add("Unsold ~{value}", "Unverkauft ~{value}", "Invendus ~{value}", "Sin vender ~{value}", "Não vendidos ~{value}", "Invenduti ~{value}", "Не продано ~{value}", "미판매 ~{value}", "未售出 ~{value}", "未售出 ~{value}")
add("Session", "Sitzung", "Session", "Sesión", "Sessão", "Sessione", "Сеанс", "세션", "本次游戏", "本次遊戲")
add("Today", "Heute", "Aujourd'hui", "Hoy", "Hoje", "Oggi", "Сегодня", "오늘", "今天", "今天")
add("Week", "Woche", "Semaine", "Semana", "Semana", "Settimana", "Неделя", "주간", "一周", "一週")
add("All time", "Gesamt", "Total", "Total", "Total", "Totale", "Всё время", "전체 기간", "全部时间", "全部時間")
add("Spent", "Ausgegeben", "Dépensé", "Gastado", "Gasto", "Speso", "Потрачено", "지출", "支出", "支出")
add("Summary", "Übersicht", "Résumé", "Resumen", "Resumo", "Riepilogo", "Сводка", "요약", "概览", "總覽")
add("History", "Verlauf", "Historique", "Historial", "Histórico", "Cronologia", "История", "기록", "历史", "歷史")
add("This character", "Dieser Charakter", "Ce personnage", "Este personaje", "Este personagem", "Questo personaggio", "Этот персонаж", "현재 캐릭터", "当前角色", "目前角色")
add("All characters", "Alle Charaktere", "Tous les personnages", "Todos los personajes", "Todos os personagens", "Tutti i personaggi", "Все персонажи", "모든 캐릭터", "所有角色", "所有角色")
add("Click to inspect the full session.", "Klicken, um die ganze Sitzung anzusehen.", "Cliquez pour voir toute la session.", "Haz clic para ver la sesión completa.", "Clique para ver a sessão completa.", "Clicca per vedere la sessione completa.", "Нажмите, чтобы открыть весь сеанс.", "클릭하면 세션 전체를 볼 수 있습니다.", "点击查看这次游戏的完整明细。", "點擊查看這次遊戲的完整明細。")
add("({pct}% of spent)", "({pct}% der Ausgaben)", "({pct} % des dépenses)", "({pct}% del gasto)", "({pct}% dos gastos)", "({pct}% della spesa)", "({pct}% расходов)", "(지출의 {pct}% 차지)", "（{pct}% 的支出）", "（{pct}% 的支出）")
add("({pct}% of earned)", "({pct}% der Einnahmen)", "({pct} % des gains)", "({pct}% de lo ganado)", "({pct}% dos ganhos)", "({pct}% del guadagno)", "({pct}% заработка)", "(수입의 {pct}% 차지)", "（{pct}% 的收入）", "（{pct}% 的收入）")
add("Click to hide the items.", "Klicken, um die Gegenstände auszublenden.", "Cliquez pour masquer les objets.", "Haz clic para ocultar los objetos.", "Clique para ocultar os itens.", "Clicca per nascondere gli oggetti.", "Нажмите, чтобы скрыть предметы.", "클릭하면 아이템을 숨깁니다.", "点击隐藏物品。", "點擊隱藏物品。")
add("Click to show the items.", "Klicken, um die Gegenstände anzuzeigen.", "Cliquez pour afficher les objets.", "Haz clic para mostrar los objetos.", "Clique para mostrar os itens.", "Clicca per mostrare gli oggetti.", "Нажмите, чтобы показать предметы.", "클릭하면 아이템을 표시합니다.", "点击显示物品。", "點擊顯示物品。")
add("Click to hide this list.", "Klicken, um diese Liste auszublenden.", "Cliquez pour masquer cette liste.", "Haz clic para ocultar esta lista.", "Clique para ocultar esta lista.", "Clicca per nascondere questo elenco.", "Нажмите, чтобы скрыть этот список.", "클릭하면 이 목록을 숨깁니다.", "点击隐藏此列表。", "點擊隱藏此列表。")
add("Click to show this list.", "Klicken, um diese Liste anzuzeigen.", "Cliquez pour afficher cette liste.", "Haz clic para mostrar esta lista.", "Clique para mostrar esta lista.", "Clicca per mostrare questo elenco.", "Нажмите, чтобы показать этот список.", "클릭하면 이 목록을 표시합니다.", "点击显示此列表。", "點擊顯示此列表。")
add("{n} sold", "{n} verkauft", "vendus : {n}", "vendidos: {n}", "vendidos: {n}", "venduti: {n}", "продано: {n}", "{n}개 판매", "已售 {n}", "已售 {n}")
add("{n} held", "{n} im Besitz", "en stock : {n}", "en posesión: {n}", "em estoque: {n}", "posseduti: {n}", "в наличии: {n}", "{n}개 보유", "持有 {n}", "持有 {n}")
add("{n} listed", "{n} eingestellt", "en vente : {n}", "en venta: {n}", "à venda: {n}", "in vendita: {n}", "выставлено: {n}", "{n}개 등록", "上架 {n}", "上架 {n}")
add("picked up {date}", "erhalten: {date}", "obtenu : {date}", "obtenido: {date}", "obtido: {date}", "ottenuto: {date}", "получено: {date}", "{date} 획득", "{date}获得", "{date}獲得")
add("picked up {from} to {to}", "erhalten: {from} bis {to}", "obtenu : du {from} au {to}", "obtenido: del {from} al {to}", "obtido: de {from} a {to}", "ottenuto: dal {from} al {to}", "получено: {from} – {to}", "{from} ~ {to} 획득", "{from}至{to}获得", "{from}至{to}獲得")
add("pickup not seen", "Erhalt nicht erfasst", "obtention non enregistrée", "obtención no registrada", "obtenção não registrada", "ottenimento non registrato", "получение не замечено", "획득 기록 없음", "未记录获得时间", "未記錄獲得時間")
add("Coffer didn't see this arrive", "Coffer hat den Erhalt nicht erfasst", "Coffer n'a pas vu cet objet arriver", "Coffer no vio llegar este objeto", "O Coffer não viu este item chegar", "Coffer non ha visto arrivare questo oggetto", "Coffer не заметил, как появился этот предмет", "Coffer가 획득을 기록하지 못했습니다", "Coffer 没有记录到此物品的获得", "Coffer 沒有記錄到此物品的獲得")
add("and {n} more session", "und {n} weitere Sitzung", "et {n} autre session", "y {n} sesión más", "e mais {n} sessão", "e {n} altra sessione", "и ещё {n} сеанс", "외 세션 {n}개", "以及另外 {n} 次游戏", "以及另外 {n} 次遊戲")
add("and {n} more sessions", "und {n} weitere Sitzungen", "et {n} autres sessions", "y {n} sesiones más", "e mais {n} sessões", "e altre {n} sessioni", "и ещё сеансов: {n}", "외 세션 {n}개", "以及另外 {n} 次游戏", "以及另外 {n} 次遊戲")
add("Unknown zone", "Unbekanntes Gebiet", "Zone inconnue", "Zona desconocida", "Zona desconhecida", "Zona sconosciuta", "Неизвестная зона", "알 수 없는 지역", "未知区域", "未知區域")
add("Settings", "Einstellungen", "Paramètres", "Ajustes", "Configurações", "Impostazioni", "Настройки", "설정", "设置", "設定")
add("Run name", "Name", "Nom", "Nombre", "Nome", "Nome", "Название", "이름", "名称", "名稱")
add("Save name", "Name speichern", "Enregistrer", "Guardar nombre", "Salvar nome", "Salva nome", "Сохранить", "이름 저장", "保存名称", "儲存名稱")
add("< Back", "< Zurück", "< Retour", "< Volver", "< Voltar", "< Indietro", "< Назад", "< 뒤로", "< 返回", "< 返回")
add("EARNED", "VERDIENT", "GAGNÉ", "GANADO", "GANHO", "GUADAGNATO", "ЗАРАБОТАНО", "수입", "收入", "收入")
add("SPENT", "AUSGEGEBEN", "DÉPENSÉ", "GASTADO", "GASTO", "SPESO", "ПОТРАЧЕНО", "지출", "支出", "支出")
add("CASH NET", "NETTO", "SOLDE NET", "SALDO NETO", "SALDO LÍQUIDO", "SALDO NETTO", "ИТОГ", "순수익", "净收入", "淨收入")
add("PER HOUR", "PRO STUNDE", "PAR HEURE", "POR HORA", "POR HORA", "ALL'ORA", "В ЧАС", "시간당", "每小时", "每小時")
add("Report a problem", "Problem melden", "Signaler un problème", "Informar de un problema", "Relatar um problema", "Segnala un problema", "Сообщить о проблеме", "문제 신고", "报告问题", "回報問題")
add("%b %d %H:%M", "%d. %b %H:%M", "%d %b %H:%M", "%d %b %H:%M", "%d %b %H:%M", "%d %b %H:%M", "%d %b %H:%M", "%b %d일 %H:%M", "%b%d日 %H:%M", "%b%d日 %H:%M")
add("Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer • {label} • {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}", "Coffer · {label} · {who}")
add("n/a", "k. A.", "n/d", "n/d", "n/d", "n/d", "н/д", "없음", "无", "無")
add("Older shared days appear only under All characters.", "Ältere Tage mehrerer Charaktere erscheinen nur unter „Alle Charaktere“.", "Les anciens jours groupés n'apparaissent que dans « Tous les personnages ».", "Los días antiguos con varios personajes solo aparecen en «Todos los personajes».", "Dias antigos com vários personagens só aparecem em “Todos os personagens”.", "I giorni passati con più personaggi compaiono solo in «Tutti i personaggi».", "Старые дни с несколькими персонажами видны только в режиме «Все персонажи».", "여러 캐릭터가 합쳐진 이전 날짜는 '모든 캐릭터'에서만 표시됩니다.", "多个角色合并的较早日期只在“所有角色”中显示。", "多個角色合併的較早日期只在「所有角色」中顯示。")
add("Nothing spent.", "Nichts ausgegeben.", "Aucune dépense.", "No has gastado nada.", "Nada gasto.", "Nessuna spesa.", "Расходов нет.", "지출이 없습니다.", "没有支出。", "沒有支出。")
add("No sessions yet.", "Noch keine Sitzungen.", "Aucune session pour l'instant.", "Aún no hay sesiones.", "Nenhuma sessão ainda.", "Ancora nessuna sessione.", "Сеансов пока нет.", "아직 세션이 없습니다.", "暂无游戏记录。", "暫無遊戲紀錄。")
add("Nothing earned yet.", "Noch nichts verdient.", "Aucun gain pour l'instant.", "Aún no has ganado nada.", "Nada ganho ainda.", "Ancora nessun guadagno.", "Пока ничего не заработано.", "아직 수입이 없습니다.", "暂无收入。", "暫無收入。")
add("Best: {origin}", "Beste Quelle: {origin}", "Meilleure source : {origin}", "Mejor fuente: {origin}", "Melhor fonte: {origin}", "Fonte migliore: {origin}", "Лучший источник: {origin}", "최고 수입원: {origin}", "最佳来源：{origin}", "最佳來源：{origin}")
add("Unsold (est.)", "Unverkauft (geschätzt)", "Invendus (estim.)", "Sin vender (est.)", "Não vendidos (est.)", "Invenduti (stima)", "Не продано (оценка)", "미판매 (추정)", "未售出（估算）", "未售出（估算）")
add("This session", "Diese Sitzung", "Cette session", "Esta sesión", "Esta sessão", "Questa sessione", "Этот сеанс", "이번 세션", "本次游戏", "本次遊戲")
add("Click to open or close the window. Right-click for settings.", "Klicken, um das Fenster zu öffnen oder zu schließen. Rechtsklick für Einstellungen.", "Cliquez pour ouvrir ou fermer la fenêtre. Clic droit pour les paramètres.", "Haz clic para abrir o cerrar la ventana. Clic derecho para los ajustes.", "Clique para abrir ou fechar a janela. Clique com o botão direito para as configurações.", "Clicca per aprire o chiudere la finestra. Clic destro per le impostazioni.", "Нажмите, чтобы открыть или закрыть окно. Правый клик — настройки.", "클릭하면 창을 열거나 닫습니다. 오른쪽 클릭하면 설정을 엽니다.", "点击打开或关闭窗口。右键点击打开设置。", "點擊開啟或關閉視窗。右鍵點擊開啟設定。")
add("Click to open or close the window.", "Klicken, um das Fenster zu öffnen oder zu schließen.", "Cliquez pour ouvrir ou fermer la fenêtre.", "Haz clic para abrir o cerrar la ventana.", "Clique para abrir ou fechar a janela.", "Clicca per aprire o chiudere la finestra.", "Нажмите, чтобы открыть или закрыть окно.", "클릭하면 창을 열거나 닫습니다.", "点击打开或关闭窗口。", "點擊開啟或關閉視窗。")

-- LogTab.lua
add("Transfer", "Transfer", "Transfert", "Transferencia", "Transferência", "Trasferimento", "Перевод", "이체", "转账", "轉帳")
add("%b %d %Y", "%d. %b %Y", "%d %b %Y", "%d %b %Y", "%d %b %Y", "%d %b %Y", "%d %b %Y", "%Y년 %b %d일", "%Y年%b%d日", "%Y年%b%d日")
add("Picked up in {where}", "Erhalten: {where}", "Obtenu : {where}", "Obtenido: {where}", "Obtido: {where}", "Ottenuto: {where}", "Получено: {where}", "획득: {where}", "获得于{where}", "獲得於{where}")
add("an earlier session", "in einer früheren Sitzung", "lors d'une session précédente", "en una sesión anterior", "em uma sessão anterior", "in una sessione precedente", "в прошлом сеансе", "이전 세션", "之前的游戏", "之前的遊戲")
add(" on {character}", " mit {character}", " avec {character}", " con {character}", " com {character}", " con {character}", " персонажем {character}", " (캐릭터: {character})", "（角色：{character}）", "（角色：{character}）")
add(", in {zone}", ", in {zone}", ", dans {zone}", ", en {zone}", ", em {zone}", ", in {zone}", ", в зоне {zone}", ", 지역: {zone}", "，区域：{zone}", "，區域：{zone}")
add(", from {mob}", ", von {mob}", ", sur {mob}", ", de {mob}", ", de {mob}", ", da {mob}", ", противник: {mob}", ", 몬스터: {mob}", "，怪物：{mob}", "，怪物：{mob}")
add("%b %d %Y %H:%M", "%d. %b %Y %H:%M", "%d %b %Y %H:%M", "%d %b %Y %H:%M", "%d %b %Y %H:%M", "%d %b %Y %H:%M", "%d %b %Y %H:%M", "%Y년 %b %d일 %H:%M", "%Y年%b%d日 %H:%M", "%Y年%b%d日 %H:%M")
add("{n} coins, {from} - {to}", "Erbeutetes Geld ×{n}, {from} - {to}", "Argent ramassé ×{n}, {from} - {to}", "Monedas del botín ×{n}, {from} - {to}", "Moedas saqueadas ×{n}, {from} - {to}", "Monete del bottino ×{n}, {from} - {to}", "Добытые деньги ×{n}, {from} - {to}", "획득한 금화 ×{n}, {from} - {to}", "拾取的金币 ×{n}，{from} - {to}", "拾取的金幣 ×{n}，{from} - {to}")
add("Coffer didn't see where these came from", "Coffer hat nicht gesehen, woher diese Gegenstände stammen", "Coffer n'a pas vu d'où ils venaient", "Coffer no vio de dónde salieron", "O Coffer não viu de onde vieram", "Coffer non ha visto da dove provenivano", "Coffer не знает, откуда они взялись", "Coffer가 이 아이템의 출처를 확인하지 못했습니다", "Coffer 未看到这些物品的来源", "Coffer 未看到這些物品的來源")
add("Coffer guessed this activity from the item's type", "Coffer hat diese Aktivität aus der Gegenstandsart abgeleitet", "Coffer a déduit cette activité du type de l'objet", "Coffer dedujo esta actividad del tipo de objeto", "O Coffer deduziu esta atividade pelo tipo do item", "Coffer ha stimato questa attività dal tipo di oggetto", "Занятие определено Coffer по типу предмета", "Coffer가 아이템 종류로 이 활동을 추정했습니다", "Coffer 根据物品类型推测了此活动", "Coffer 根據物品類型推測了此活動")
add("Cost {cost}, profit {profit}", "Kosten {cost}, Gewinn {profit}", "Coût {cost}, bénéfice {profit}", "Coste {cost}, beneficio {profit}", "Custo {cost}, lucro {profit}", "Costo {cost}, profitto {profit}", "Стоимость {cost}, прибыль {profit}", "비용 {cost}, 이익 {profit}", "成本 {cost}，利润 {profit}", "成本 {cost}，利潤 {profit}")
add("You moved this from {where}. Pick that again to undo.", "Du hast dies aus „{where}“ verschoben. Wähle diese Kategorie erneut, um es rückgängig zu machen.", "Vous l'avez déplacé depuis « {where} ». Choisissez à nouveau cette catégorie pour annuler.", "Lo moviste desde «{where}». Vuelve a elegir esa categoría para deshacerlo.", "Você moveu isto de “{where}”. Escolha de novo para desfazer.", "L'hai spostato da «{where}». Scegli di nuovo quella categoria per annullare.", "Вы перенесли это из категории «{where}». Выберите её снова, чтобы отменить.", "'{where}'에서 옮겼습니다. 되돌리려면 다시 선택하세요.", "你将其从“{where}”移出。再次选择该分类即可撤销。", "你將其從「{where}」移出。再次選擇該分類即可復原。")
add("Click to file it elsewhere.", "Klicken, um es anders einzuordnen.", "Cliquez pour le classer ailleurs.", "Haz clic para clasificarlo en otro sitio.", "Clique para classificar em outro lugar.", "Clicca per classificarlo altrove.", "Нажмите, чтобы перенести в другую категорию.", "클릭하면 다른 곳으로 분류합니다.", "点击改为其他分类。", "點擊改為其他分類。")
add("{label} (Coffer's)", "{label} (laut Coffer)", "{label} (Coffer)", "{label} (Coffer)", "{label} (Coffer)", "{label} (Coffer)", "{label} (Coffer)", "{label} (Coffer 기준)", "{label}（Coffer 判定）", "{label}（Coffer 判定）")
add("Show {n} more", "Mehr anzeigen ({n})", "Afficher {n} de plus", "Mostrar {n} más", "Mostrar mais {n}", "Mostra altri {n}", "Показать ещё {n}", "{n}개 더 보기", "再显示 {n} 条", "再顯示 {n} 條")
add("Log", "Protokoll", "Journal", "Registro", "Registro", "Registro", "Журнал", "내역", "收支明细", "收支明細")
add("No gold changes in this range.", "Keine Goldänderungen in diesem Zeitraum.", "Aucun mouvement d'or sur cette période.", "No hay cambios de oro en este periodo.", "Nenhuma mudança de ouro neste período.", "Nessun movimento d'oro in questo periodo.", "За этот период золото не менялось.", "이 기간에는 골드 변동이 없습니다.", "此时间段内没有金币变动。", "此時間段內沒有金幣變動。")

-- Log.lua
add("Trade", "Handel", "Échange", "Intercambio", "Negociação", "Scambio", "Обмен", "거래", "交易", "交易")
add("Crafting order refund", "Auftragserstattung", "Remboursement de commande", "Reembolso de pedido", "Reembolso de pedido", "Rimborso dell'ordine", "Возврат за заказ", "제작 주문 환불", "制造订单退款", "製作訂單退款")
add("AH refund", "AH-Erstattung", "Remboursement HV", "Reembolso de subasta", "Reembolso do leilão", "Rimborso d'asta", "Возврат с аукциона", "경매장 환불", "拍卖行退款", "拍賣場退款")
add("AH deposit back", "AH-Anzahlung zurück", "Dépôt HV rendu", "Depósito de subasta devuelto", "Depósito do leilão devolvido", "Deposito d'asta restituito", "Возврат залога аукциона", "경매장 보증금 반환", "拍卖行保证金退还", "拍賣場保證金退還")
add("Vendor sale", "Händlerverkauf", "Vente au marchand", "Venta a vendedor", "Venda ao comerciante", "Vendita al mercante", "Продажа торговцу", "상인 판매", "卖给商人", "賣給商人")
add("AH sale", "AH-Verkauf", "Vente HV", "Venta en subasta", "Venda no leilão", "Vendita all'asta", "Продажа на аукционе", "경매장 판매", "拍卖行售出", "拍賣場售出")
add("Quest reward", "Questbelohnung", "Récompense de quête", "Recompensa de misión", "Recompensa de missão", "Ricompensa della missione", "Награда за задание", "퀘스트 보상", "任务奖励", "任務獎勵")
add("Crafting order commission", "Auftragsprovision", "Commission de commande", "Comisión de pedido", "Comissão de pedido", "Commissione dell'ordine", "Комиссия за заказ", "제작 주문 수수료", "制造订单佣金", "製作訂單佣金")

-- SalesTab.lua
add("Unknown item", "Unbekannter Gegenstand", "Objet inconnu", "Objeto desconocido", "Item desconhecido", "Oggetto sconosciuto", "Неизвестный предмет", "알 수 없는 아이템", "未知物品", "未知物品")
add("Profit counts the {n} units whose cost Coffer knows.", "Der Gewinn zählt nur die {n} Stück, deren Kosten Coffer kennt.", "Le bénéfice ne compte que les unités dont Coffer connaît le coût : {n}.", "El beneficio solo cuenta las unidades cuyo coste conoce Coffer: {n}.", "O lucro só conta as unidades cujo custo o Coffer conhece: {n}.", "Il profitto conta solo le unità di cui Coffer conosce il costo: {n}.", "Прибыль учитывает только единицы, стоимость которых знает Coffer: {n}.", "이익은 Coffer가 비용을 아는 {n}개만 계산합니다.", "利润只计算 Coffer 知道成本的 {n} 件。", "利潤只計算 Coffer 知道成本的 {n} 件。")
add("Click to see each sale.", "Klicken, um jeden Verkauf zu sehen.", "Cliquez pour voir chaque vente.", "Haz clic para ver cada venta.", "Clique para ver cada venda.", "Clicca per vedere ogni vendita.", "Нажмите, чтобы увидеть каждую продажу.", "클릭하면 각 판매를 볼 수 있습니다.", "点击查看每笔销售。", "點擊查看每筆銷售。")
add("sold {n}", "{n} verkauft", "vendus : {n}", "vendidos: {n}", "vendidos: {n}", "venduti: {n}", "продано: {n}", "{n}개 판매", "已售 {n}", "已售 {n}")
add("avg {price}", "Ø {price}", "moy. {price}", "media {price}", "média {price}", "media {price}", "ср. {price}", "평균 {price}", "均价 {price}", "均價 {price}")
add("({low}-{high})", "({low}-{high})", "({low}-{high})", "({low}-{high})", "({low}-{high})", "({low}-{high})", "({low}-{high})", "({low}-{high})", "（{low}-{high}）", "（{low}-{high}）")
add("profit ~{profit} each", "Gewinn ~{profit} je Stück", "bénéfice ~{profit} l'unité", "beneficio ~{profit} por unidad", "lucro ~{profit} por unidade", "profitto ~{profit} per unità", "прибыль ~{profit} за шт.", "개당 이익 ~{profit}", "每件利润 ~{profit}", "每件利潤 ~{profit}")
add("profit {profit} each", "Gewinn {profit} je Stück", "bénéfice {profit} l'unité", "beneficio {profit} por unidad", "lucro {profit} por unidade", "profitto {profit} per unità", "прибыль {profit} за шт.", "개당 이익 {profit}", "每件利润 {profit}", "每件利潤 {profit}")
add("{price} each", "je {price}", "{price} l'unité", "{price} cada uno", "{price} cada", "{price} ciascuno", "по {price}", "개당 {price}", "每个 {price}", "每個 {price}")
add("Newest sale first", "Neueste Verkäufe zuerst", "Ventes récentes d'abord", "Ventas recientes primero", "Vendas recentes primeiro", "Vendite recenti prima", "Сначала новые продажи", "최근 판매순", "最新销售在前", "最新銷售在前")
add("Most gold first", "Meistes Gold zuerst", "Plus d'or d'abord", "Más oro primero", "Mais ouro primeiro", "Più oro prima", "Сначала больше золота", "골드 많은 순", "金币最多在前", "金幣最多在前")
add("click to sort by gold", "klicken, um nach Gold zu sortieren", "cliquez pour trier par or", "haz clic para ordenar por oro", "clique para ordenar por ouro", "clicca per ordinare per oro", "нажмите, чтобы сортировать по золоту", "클릭하면 골드순 정렬", "点击按金币排序", "點擊按金幣排序")
add("click to sort by newest sale", "klicken, um nach neuestem Verkauf zu sortieren", "cliquez pour trier par vente récente", "haz clic para ordenar por venta reciente", "clique para ordenar por venda recente", "clicca per ordinare per vendita recente", "нажмите, чтобы сортировать по новизне", "클릭하면 최근 판매순 정렬", "点击按最新销售排序", "點擊按最新銷售排序")
add("+ {n} earlier units sold, no dates", "+ {n} Stück früher verkauft, ohne Datum", "+ unités vendues plus tôt, sans date : {n}", "+ unidades vendidas antes, sin fecha: {n}", "+ unidades vendidas antes, sem data: {n}", "+ unità vendute prima, senza data: {n}", "+ продано ранее, без даты: {n}", "+ 이전 판매 {n}개, 날짜 없음", "+ 之前售出 {n} 件，无日期", "+ 之前售出 {n} 件，無日期")
add("AH Sales", "AH-Verkäufe", "Ventes HV", "Subastas", "Leilões", "Aste", "Аукцион", "경매장 판매", "拍卖行销售", "拍賣場銷售")
add("No auction sales yet.", "Noch keine AH-Verkäufe.", "Aucune vente HV pour l'instant.", "Aún no hay ventas en subasta.", "Nenhuma venda no leilão ainda.", "Ancora nessuna vendita all'asta.", "Продаж на аукционе пока нет.", "아직 경매장 판매가 없습니다.", "暂无拍卖行销售。", "暫無拍賣場銷售。")

-- WealthTab.lua
add("Total {price}", "Gesamt {price}", "Total {price}", "Total {price}", "Total {price}", "Totale {price}", "Всего {price}", "합계 {price}", "总计 {price}", "總計 {price}")
add("Warband bank {price}", "Kriegsmeutenbank {price}", "Banque de bataillon {price}", "Banco de la banda guerrera {price}", "Banco do Bando de Guerra {price}", "Banca della brigata {price}", "Банк отряда {price}", "전투부대 은행 {price}", "战团银行 {price}", "戰隊銀行 {price}")
add("Wealth", "Vermögen", "Fortune", "Riqueza", "Riqueza", "Ricchezza", "Богатство", "재산", "财富", "財富")
add("No gold history yet.", "Noch kein Goldverlauf.", "Aucun historique d'or pour l'instant.", "Aún no hay historial de oro.", "Nenhum histórico de ouro ainda.", "Ancora nessuno storico dell'oro.", "Истории золота пока нет.", "아직 골드 기록이 없습니다.", "暂无金币记录。", "暫無金幣紀錄。")

-- Wealth.lua
add("%b %d", "%d. %b", "%d %b", "%d %b", "%d %b", "%d %b", "%d %b", "%b %d일", "%b%d日", "%b%d日")
add("Week to {date}", "Woche bis {date}", "Semaine jusqu'au {date}", "Semana hasta el {date}", "Semana até {date}", "Settimana fino al {date}", "Неделя по {date}", "{date}까지 한 주", "截至{date}的一周", "截至{date}的一週")
add("%b %d %H:00", "%d. %b %H:00", "%d %b %H:00", "%d %b %H:00", "%d %b %H:00", "%d %b %H:00", "%d %b %H:00", "%b %d일 %H:00", "%b%d日 %H:00", "%b%d日 %H:00")
add("End {money}", "Endstand {money}", "Solde final {money}", "Final {money}", "Final {money}", "Finale {money}", "В конце: {money}", "종료 시 {money}", "期末 {money}", "期末 {money}")
add("Now {money}", "Jetzt {money}", "Solde actuel {money}", "Ahora {money}", "Agora {money}", "Ora {money}", "Сейчас: {money}", "현재 {money}", "当前 {money}", "目前 {money}")
add("warband {money}", "Kriegsmeute {money}", "bataillon {money}", "banda guerrera {money}", "bando de guerra {money}", "brigata {money}", "банк отряда: {money}", "전투부대 {money}", "战团 {money}", "戰隊 {money}")
add("+{money} this period", "+{money} in diesem Zeitraum", "+{money} sur la période", "+{money} en este periodo", "+{money} neste período", "+{money} in questo periodo", "+{money} за период", "이 기간 +{money}", "本期 +{money}", "本期 +{money}")
add("-{money} this period", "-{money} in diesem Zeitraum", "-{money} sur la période", "-{money} en este periodo", "-{money} neste período", "-{money} in questo periodo", "-{money} за период", "이 기간 -{money}", "本期 -{money}", "本期 -{money}")

-- RecordsTab.lua
add("Sunday", "Sonntag", "dimanche", "domingo", "domingo", "domenica", "воскресенье", "일요일", "星期日", "星期日")
add("Monday", "Montag", "lundi", "lunes", "segunda-feira", "lunedì", "понедельник", "월요일", "星期一", "星期一")
add("Tuesday", "Dienstag", "mardi", "martes", "terça-feira", "martedì", "вторник", "화요일", "星期二", "星期二")
add("Wednesday", "Mittwoch", "mercredi", "miércoles", "quarta-feira", "mercoledì", "среда", "수요일", "星期三", "星期三")
add("Thursday", "Donnerstag", "jeudi", "jueves", "quinta-feira", "giovedì", "четверг", "목요일", "星期四", "星期四")
add("Friday", "Freitag", "vendredi", "viernes", "sexta-feira", "venerdì", "пятница", "금요일", "星期五", "星期五")
add("Saturday", "Samstag", "samedi", "sábado", "sábado", "sabato", "суббота", "토요일", "星期六", "星期六")
add("%b %d-{to}", "%d.-{to}. %b", "%d-{to} %b", "%d-{to} %b", "%d-{to} %b", "%d-{to} %b", "%d-{to} %b", "%b %d일-{to}일", "%b%d日-{to}日", "%b%d日-{to}日")
add("{from}-{to}", "{from}-{to}", "{from}-{to}", "{from}-{to}", "{from}-{to}", "{from}-{to}", "{from}-{to}", "{from}-{to}", "{from}-{to}", "{from}-{to}")
add('"{name}"', "„{name}“", "« {name} »", "«{name}»", "“{name}”", "«{name}»", "«{name}»", "'{name}'", "“{name}”", "「{name}」")
add("Click to open the session.", "Klicken, um die Sitzung zu öffnen.", "Cliquez pour ouvrir la session.", "Haz clic para abrir la sesión.", "Clique para abrir a sessão.", "Clicca per aprire la sessione.", "Нажмите, чтобы открыть сеанс.", "클릭하면 세션을 엽니다.", "点击打开这次游戏。", "點擊開啟這次遊戲。")
add("Its session is in the daily totals now.", "Die Sitzung ist jetzt in den Tagessummen enthalten.", "Sa session est désormais incluse dans les totaux du jour.", "Su sesión ya forma parte de los totales diarios.", "A sessão agora faz parte dos totais diários.", "La sessione ora fa parte dei totali giornalieri.", "Этот сеанс теперь входит в итоги по дням.", "이 세션은 이제 일별 합계에 포함되어 있습니다.", "这次游戏现已并入每日总计。", "這次遊戲現已併入每日總計。")
add("current {n}", "aktuell: {n}", "en cours : {n}", "actual: {n}", "atual: {n}", "attuale: {n}", "текущая: {n}", "현재 {n}", "当前 {n}", "目前 {n}")
add("longest {n}", "längste: {n}", "plus longue : {n}", "más larga: {n}", "mais longa: {n}", "più lunga: {n}", "самая длинная: {n}", "최장 {n}", "最长 {n}", "最長 {n}")
add("Weeks start on {day}, the weekly reset.", "Wochen beginnen am {day}, dem Tag des wöchentlichen Resets.", "Les semaines commencent le {day}, jour de la réinitialisation hebdomadaire.", "Las semanas empiezan el {day}, día del reinicio semanal.", "As semanas começam no dia do reinício semanal: {day}.", "Le settimane iniziano di {day}, giorno del reset settimanale.", "Недели начинаются в день еженедельного сброса: {day}.", "한 주는 주간 초기화 요일인 {day}에 시작합니다.", "每周从{day}开始，即每周重置日。", "每週從{day}開始，即每週重置日。")
add("All time · {who}", "Gesamt · {who}", "Total · {who}", "Total · {who}", "Total · {who}", "Totale · {who}", "Всё время • {who}", "전체 기간 · {who}", "全部时间 · {who}", "全部時間 · {who}")
add("Records", "Rekorde", "Records", "Récords", "Recordes", "Record", "Рекорды", "최고 기록", "最佳纪录", "最佳紀錄")
add("Best session", "Beste Sitzung", "Meilleure session", "Mejor sesión", "Melhor sessão", "Miglior sessione", "Лучший сеанс", "최고 세션", "最佳单次游戏", "最佳單次遊戲")
add("Best day", "Bester Tag", "Meilleur jour", "Mejor día", "Melhor dia", "Miglior giorno", "Лучший день", "최고의 하루", "最佳单日", "最佳單日")
add("Click to open that date.", "Klicken, um diesen Tag zu öffnen.", "Cliquez pour ouvrir cette date.", "Haz clic para abrir esa fecha.", "Clique para abrir essa data.", "Clicca per aprire quella data.", "Нажмите, чтобы открыть этот день.", "클릭하면 그 날짜를 엽니다.", "点击打开该日期。", "點擊開啟該日期。")
add("Best week", "Beste Woche", "Meilleure semaine", "Mejor semana", "Melhor semana", "Miglior settimana", "Лучшая неделя", "최고의 한 주", "最佳单周", "最佳單週")
add("Click to open that week.", "Klicken, um diese Woche zu öffnen.", "Cliquez pour ouvrir cette semaine.", "Haz clic para abrir esa semana.", "Clique para abrir essa semana.", "Clicca per aprire quella settimana.", "Нажмите, чтобы открыть эту неделю.", "클릭하면 그 주를 엽니다.", "点击打开该周。", "點擊開啟該週。")
add("Best gold/hour", "Bestes Gold/Std.", "Meilleur or/h", "Mejor oro/h", "Melhor ouro/h", "Miglior oro/h", "Лучший доход в час", "최고 시간당 골드", "最高每小时金币", "最高每小時金幣")
add("Click to open Wealth on All time.", "Klicken, um „Vermögen“ für „Gesamt“ zu öffnen.", "Cliquez pour ouvrir « Fortune » sur « Total ».", "Haz clic para abrir «Riqueza» en «Total».", "Clique para abrir “Riqueza” em “Total”.", "Clicca per aprire «Ricchezza» su «Totale».", "Нажмите, чтобы открыть «Богатство» за всё время.", "클릭하면 '재산'을 '전체 기간'으로 엽니다.", "点击以“全部时间”打开“财富”。", "點擊以「全部時間」開啟「財富」。")
add("Most gold", "Meistes Gold", "Le plus d'or", "Más oro", "Mais ouro", "Più oro", "Больше всего золота", "최대 골드", "最多金币", "最多金幣")
add("{item} ×{n} · {date}", "{item} ×{n} · {date}", "{item} ×{n} · {date}", "{item} ×{n} · {date}", "{item} ×{n} · {date}", "{item} ×{n} · {date}", "{item} ×{n} • {date}", "{item} ×{n} · {date}", "{item} ×{n} · {date}", "{item} ×{n} · {date}")
add("Biggest AH sale", "Größter AH-Verkauf", "Plus grande vente HV", "Mayor venta en subasta", "Maior venda no leilão", "Maggior vendita all'asta", "Крупнейшая продажа на аукционе", "최대 경매장 판매", "拍卖行最大单笔销售", "拍賣場最大單筆銷售")
add("Click to open AH Sales on All time.", "Klicken, um „AH-Verkäufe“ für „Gesamt“ zu öffnen.", "Cliquez pour ouvrir « Ventes HV » sur « Total ».", "Haz clic para abrir «Subastas» en «Total».", "Clique para abrir “Leilões” em “Total”.", "Clicca per aprire «Aste» su «Totale».", "Нажмите, чтобы открыть «Аукцион» за всё время.", "클릭하면 '경매장 판매'를 '전체 기간'으로 엽니다.", "点击以“全部时间”打开“拍卖行销售”。", "點擊以「全部時間」開啟「拍賣場銷售」。")
add("Streaks", "Serien", "Séries", "Rachas", "Sequências", "Serie", "Серии", "연속 기록", "连续纪录", "連續紀錄")
add("Profitable days", "Tage mit Gewinn", "Jours rentables", "Días rentables", "Dias lucrativos", "Giorni redditizi", "Прибыльные дни", "흑자인 날", "盈利日", "盈利日")
add("Days when no money changed hands are skipped.", "Tage ohne Geldbewegung werden übersprungen.", "Les jours sans mouvement d'argent sont ignorés.", "Se omiten los días sin movimientos de dinero.", "Dias sem movimentação de dinheiro são ignorados.", "I giorni senza movimenti di denaro vengono saltati.", "Дни без движения денег пропускаются.", "돈이 오가지 않은 날은 건너뜁니다.", "没有金钱往来的日子会被跳过。", "沒有金錢往來的日子會被跳過。")
add("Profitable weeks", "Wochen mit Gewinn", "Semaines rentables", "Semanas rentables", "Semanas lucrativas", "Settimane redditizie", "Прибыльные недели", "흑자인 주", "盈利周", "盈利週")
add("No records yet.", "Noch keine Rekorde.", "Aucun record pour l'instant.", "Aún no hay récords.", "Nenhum recorde ainda.", "Ancora nessun record.", "Рекордов пока нет.", "아직 최고 기록이 없습니다.", "暂无最佳纪录。", "暫無最佳紀錄。")

-- BoardTab.lua
add("No one on the board yet. Farm herbs, ore, leather, fish or mobs for 30 minutes to get on it.", "Noch niemand auf der Rangliste. Farme 30 Minuten lang Kräuter, Erz, Leder, Fisch oder Gegner, um draufzukommen.", "Personne au classement pour l'instant. Farmez des herbes, du minerai, du cuir, du poisson ou des monstres pendant 30 minutes pour y figurer.", "Aún no hay nadie en el ranking. Farmea hierbas, mineral, cuero, peces o enemigos durante 30 minutos para entrar.", "Ninguém no ranking ainda. Farme ervas, minério, couro, peixes ou inimigos por 30 minutos para entrar.", "Ancora nessuno in classifica. Farma erbe, minerali, pelle, pesce o nemici per 30 minuti per entrarci.", "В рейтинге пока никого нет. Собирайте травы, руду, кожу, ловите рыбу или бейте противников 30 минут, чтобы попасть в рейтинг.", "아직 순위표에 아무도 없습니다. 약초, 광석, 가죽, 물고기, 몬스터 중 하나를 30분 동안 파밍하면 올라갑니다.", "排行榜上还没有人。刷草药、矿石、皮革、鱼或怪物 30 分钟即可上榜。", "排行榜上還沒有人。刷草藥、礦石、皮革、魚或怪物 30 分鐘即可上榜。")
add("Last heard {date}", "Zuletzt gemeldet: {date}", "Dernière mise à jour : {date}", "Última actualización: {date}", "Última atualização: {date}", "Ultimo aggiornamento: {date}", "Последнее обновление: {date}", "마지막 업데이트: {date}", "最后更新：{date}", "最後更新：{date}")
add("{n} day ago", "vor {n} Tag", "il y a {n} jour", "hace {n} día", "há {n} dia", "{n} giorno fa", "{n} день назад", "{n}일 전", "{n} 天前", "{n} 天前")
add("{n} days ago", "vor {n} Tagen", "il y a {n} jours", "hace {n} días", "há {n} dias", "{n} giorni fa", "{n} дн. назад", "{n}일 전", "{n} 天前", "{n} 天前")
add("Hide {name}", "{name} ausblenden", "Masquer {name}", "Ocultar a {name}", "Ocultar {name}", "Nascondi {name}", "Скрыть {name}", "{name} 숨기기", "隐藏 {name}", "隱藏 {name}")
add("lvl {level}", "Stufe {level}", "niv. {level}", "nv. {level}", "nv. {level}", "liv. {level}", "ур. {level}", "레벨 {level}", "{level} 级", "{level} 級")
add("(you)", "(du)", "(vous)", "(tú)", "(você)", "(tu)", "(вы)", "(본인)", "（你）", "（你）")
add("(test)", "(Test)", "(test)", "(prueba)", "(teste)", "(test)", "(тест)", "(테스트)", "（测试）", "（測試）")
add("Trial and Veteran accounts can't send addon messages, so this account can't share.", "Test- und Veteranenaccounts können keine Addon-Nachrichten senden, daher kann dieser Account nicht teilen.", "Les comptes d'essai et vétérans ne peuvent pas envoyer de messages d'addon, donc ce compte ne peut pas partager.", "Las cuentas de prueba y de veterano no pueden enviar mensajes de addon, así que esta cuenta no puede compartir.", "Contas de teste e de veterano não podem enviar mensagens de addon, então esta conta não pode compartilhar.", "Gli account di prova e veterani non possono inviare messaggi di addon, quindi questo account non può condividere.", "Пробные учётные записи и учётные записи ветеранов не могут отправлять сообщения аддонов, поэтому с этой учётной записи отправка невозможна.", "체험판 및 베테랑 계정은 애드온 메시지를 보낼 수 없어 이 계정으로는 공유할 수 없습니다.", "试玩账号和老兵账号无法发送插件消息，因此此账号无法分享。", "試玩帳號和老兵帳號無法傳送插件訊息，因此此帳號無法分享。")
add("Sharing is off: nobody sees your rates. Click to share.", "Teilen ist aus: Niemand sieht dein Gold pro Stunde. Klicken, um zu teilen.", "Partage désactivé : personne ne voit vos gains horaires. Cliquez pour partager.", "Compartir está desactivado: nadie ve tus ganancias por hora. Haz clic para compartir.", "Compartilhamento desativado: ninguém vê seus ganhos por hora. Clique para compartilhar.", "Condivisione disattivata: nessuno vede i tuoi guadagni orari. Clicca per condividere.", "Отправка выключена: никто не видит ваш доход в час. Нажмите, чтобы включить.", "공유 꺼짐: 아무도 시간당 수입을 볼 수 없습니다. 클릭하면 공유합니다.", "分享已关闭：没有人能看到你的每小时收入。点击开始分享。", "分享已關閉：沒有人能看到你的每小時收入。點擊開始分享。")
add("Coffer sends nothing while sharing is off. Your guild's updates still reach you; your friends' reach you once you share.", "Coffer sendet nichts, solange Teilen aus ist. Updates deiner Gilde erreichen dich trotzdem; die deiner Freunde, sobald du teilst.", "Coffer n'envoie rien tant que le partage est désactivé. Les mises à jour de votre guilde vous parviennent quand même ; celles de vos amis, dès que vous partagez.", "Coffer no envía nada mientras compartir esté desactivado. Las actualizaciones de tu hermandad te siguen llegando; las de tus amigos, cuando compartas.", "O Coffer não envia nada enquanto o compartilhamento estiver desativado. As atualizações da sua guilda continuam chegando; as dos seus amigos, quando você compartilhar.", "Coffer non invia nulla finché la condivisione è disattivata. Gli aggiornamenti della tua gilda ti arrivano comunque; quelli dei tuoi amici, quando condividi.", "Пока отправка выключена, Coffer ничего не отправляет. Обновления гильдии всё равно приходят; обновления друзей — когда вы включите отправку.", "공유가 꺼져 있으면 Coffer는 아무것도 보내지 않습니다. 길드의 업데이트는 계속 받고, 친구의 업데이트는 공유를 켜면 받습니다.", "分享关闭时 Coffer 不会发送任何内容。你仍会收到公会的更新；好友的更新要在你开始分享后才会收到。", "分享關閉時 Coffer 不會傳送任何內容。你仍會收到公會的更新；好友的更新要在你開始分享後才會收到。")
add("Sharing is on, but no one is ticked in settings, so nothing goes out. Click to stop.", "Teilen an, aber in den Einstellungen ist niemand angehakt. Klicken zum Beenden.", "Partage activé, mais personne n'est coché dans les paramètres. Cliquez pour arrêter.", "Compartir activado, pero nadie está marcado en los ajustes. Haz clic para parar.", "Compartilhamento ativado, mas ninguém está marcado nas configurações. Clique para parar.", "Condivisione attiva, ma nessuno è spuntato nelle impostazioni. Clicca per interrompere.", "Отправка включена, но в настройках никто не отмечен. Нажмите, чтобы выключить.", "공유가 켜져 있지만 설정에서 선택한 대상이 없어 아무것도 보내지 않습니다. 클릭하면 중지합니다.", "分享已开启，但设置中没有勾选任何人，因此不会发送任何内容。点击停止。", "分享已開啟，但設定中沒有勾選任何人，因此不會傳送任何內容。點擊停止。")
add("your guildmates", "deinen Gildenmitgliedern", "les membres de votre guilde", "tus compañeros de hermandad", "seus colegas de guilda", "i tuoi compagni di gilda", "вашим согильдийцам", "길드원", "公会成员", "公會成員")
add("your friends", "deinen Freunden", "vos amis", "tus amigos", "seus amigos", "i tuoi amici", "вашим друзьям", "친구", "好友", "好友")
add("your Battle.net friends", "deinen Battle.net-Freunden", "vos amis Battle.net", "tus amigos de Battle.net", "seus amigos do Battle.net", "i tuoi amici Battle.net", "вашим друзьям по Battle.net", "Battle.net 친구", "战网好友", "Battle.net 好友")
add("Sharing your rates with your guild and friends who use Coffer. Click to stop.", "Du teilst dein Gold/Std. mit Gilde und Freunden, die Coffer nutzen. Klicken zum Beenden.", "Vous partagez votre or/h avec guilde et amis utilisant Coffer. Cliquez pour arrêter.", "Compartes tu oro/h con tu hermandad y amigos que usan Coffer. Haz clic para parar.", "Compartilhando seu ouro/h com sua guilda e amigos que usam o Coffer. Clique para parar.", "Condividi il tuo oro/h con gilda e amici che usano Coffer. Clicca per interrompere.", "Ваш доход в час виден гильдии и друзьям с Coffer. Нажмите, чтобы выключить.", "길드원 및 친구 중 Coffer 사용자에게 시간당 수입을 공유하고 있습니다. 클릭하면 중지합니다.", "正在与使用 Coffer 的公会成员和好友分享你的每小时收入。点击停止。", "正在與使用 Coffer 的公會成員和好友分享你的每小時收入。點擊停止。")
add("Sharing your rates with {who} who use Coffer. Click to stop.", "Du teilst dein Gold/Std. mit {who}, die Coffer nutzen. Klicken zum Beenden.", "Vous partagez votre or/h avec {who} utilisant Coffer. Cliquez pour arrêter.", "Compartes tu oro/h con {who} que usan Coffer. Haz clic para parar.", "Compartilhando seu ouro/h com {who} que usam o Coffer. Clique para parar.", "Condividi il tuo oro/h con {who} che usano Coffer. Clicca per interrompere.", "Ваш доход в час виден {who} с Coffer. Нажмите, чтобы выключить.", "{who} 중 Coffer 사용자에게 시간당 수입을 공유하고 있습니다. 클릭하면 중지합니다.", "正在与使用 Coffer 的{who}分享你的每小时收入。点击停止。", "正在與使用 Coffer 的{who}分享你的每小時收入。點擊停止。")
add(" and ", " und ", " et ", " y ", " e ", " e ", " и ", " 및 ", "和", "和")
add("Activity: {activity} {arrow}", "Aktivität: {activity} {arrow}", "Activité : {activity} {arrow}", "Actividad: {activity} {arrow}", "Atividade: {activity} {arrow}", "Attività: {activity} {arrow}", "Занятие: {activity} {arrow}", "활동: {activity} {arrow}", "活动：{activity} {arrow}", "活動：{activity} {arrow}")
add("last 30 days", "letzte 30 Tage", "30 derniers jours", "últimos 30 días", "últimos 30 dias", "ultimi 30 giorni", "последние 30 дней", "최근 30일", "最近 30 天", "最近 30 天")
add("Activity", "Aktivität", "Activité", "Actividad", "Atividade", "Attività", "Занятие", "활동", "活动", "活動")
add("Gold per hour over the last 30 days. Click to pick another activity.", "Gold pro Stunde in den letzten 30 Tagen. Klicken, um eine andere Aktivität zu wählen.", "Or par heure sur les 30 derniers jours. Cliquez pour choisir une autre activité.", "Oro por hora en los últimos 30 días. Haz clic para elegir otra actividad.", "Ouro por hora nos últimos 30 dias. Clique para escolher outra atividade.", "Oro all'ora negli ultimi 30 giorni. Clicca per scegliere un'altra attività.", "Золото в час за последние 30 дней. Нажмите, чтобы выбрать другое занятие.", "최근 30일간의 시간당 골드입니다. 클릭하면 다른 활동을 선택합니다.", "最近 30 天的每小时金币。点击选择其他活动。", "最近 30 天的每小時金幣。點擊選擇其他活動。")
add("All farming", "Alles Farmen", "Tout le farm", "Todo el farmeo", "Todo o farm", "Tutto il farming", "Весь фарм", "모든 파밍", "全部刷金", "全部刷金")
add("Herbing, mining, skinning, fishing and mob drops together. Time spent on two at once counts once.", "Kräutersammeln, Bergbau, Kürschnern, Angeln und Beute von Gegnern zusammen. Zeit mit zwei davon zugleich zählt einmal.", "Herboristerie, minage, dépeçage, pêche et butin des monstres réunis. Le temps passé sur deux à la fois ne compte qu'une fois.", "Herboristería, minería, desuello, pesca y botín de enemigos juntos. El tiempo dedicado a dos a la vez cuenta una sola vez.", "Herborismo, mineração, esfolamento, pesca e saque de inimigos juntos. O tempo gasto em dois ao mesmo tempo conta uma vez só.", "Erbe, miniere, scuoiatura, pesca e bottino dai nemici insieme. Il tempo passato su due alla volta conta una volta sola.", "Травы, руда, шкуры, рыба и добыча с противников вместе. Время, занятое двумя делами сразу, считается один раз.", "약초 채집, 채광, 무두질, 낚시, 몬스터 전리품을 합친 값입니다. 두 가지를 동시에 한 시간은 한 번만 셉니다.", "草药、采矿、剥皮、钓鱼和怪物掉落合在一起。同时做两件事的时间只算一次。", "草藥、採礦、剝皮、釣魚和怪物掉落合在一起。同時做兩件事的時間只算一次。")
add("Other players aren't in All farming yet. Pick another activity to see them.", "Andere Spieler sind bei „Alles Farmen“ noch nicht dabei. Wähle eine andere Aktivität, um sie zu sehen.", "Les autres joueurs ne figurent pas encore dans « Tout le farm ». Choisissez une autre activité pour les voir.", "Los demás jugadores aún no aparecen en «Todo el farmeo». Elige otra actividad para verlos.", "Os outros jogadores ainda não aparecem em \"Todo o farm\". Escolha outra atividade para vê-los.", "Gli altri giocatori non sono ancora in \"Tutto il farming\". Scegli un'altra attività per vederli.", "Других игроков в рейтинге «Весь фарм» пока нет. Выберите другое занятие, чтобы увидеть их.", "다른 플레이어는 아직 모든 파밍에 포함되지 않습니다. 다른 활동을 선택하면 볼 수 있습니다.", "“全部刷金”中暂时没有其他玩家。选择其他活动即可看到他们。", "「全部刷金」中暫時沒有其他玩家。選擇其他活動即可看到他們。")
add("under 30 min", "unter 30 Min.", "moins de 30 min", "menos de 30 min", "menos de 30 min", "meno di 30 min", "меньше 30 мин", "30분 미만", "不足 30 分钟", "不足 30 分鐘")
add("No one on the board for {activity} yet.", "Noch niemand auf der Rangliste für {activity}.", "Personne n'est encore au classement pour {activity}.", "Aún no hay nadie en el ranking de {activity}.", "Ninguém no ranking de {activity} ainda.", "Ancora nessuno in classifica per {activity}.", "В рейтинге «{activity}» пока никого нет.", "아직 {activity} 순위표에 아무도 없습니다.", "{activity}排行榜上还没有人。", "{activity}排行榜上還沒有人。")
add("Board", "Rangliste", "Classement", "Ranking", "Ranking", "Classifica", "Рейтинг", "순위표", "排行榜", "排行榜")

-- Board.lua
add("{name} (echo)", "{name} (Echo)", "{name} (écho)", "{name} (eco)", "{name} (eco)", "{name} (eco)", "{name} (эхо)", "{name} (에코)", "{name}（回声）", "{name}（回聲）")
add("alt of {name}", "Twink von {name}", "reroll de {name}", "alter de {name}", "alt de {name}", "alt di {name}", "твинк {name}", "{name}의 부캐", "{name}的小号", "{name}的分身")

-- Drops.lua
add("{zone}, {area}", "{zone}, {area}", "{zone}, {area}", "{zone}, {area}", "{zone}, {area}", "{zone}, {area}", "{zone}, {area}", "{zone}, {area}", "{zone}，{area}", "{zone}，{area}")
add("Drops from:", "Beute von:", "Butin sur :", "Botín de:", "Saque de:", "Bottino da:", "Выпадает с:", "드롭 몬스터:", "掉落来源：", "掉落來源：")
add("{mob} {percent} ({k} of {n}) · {place}", "{mob} {percent} ({k} von {n}) · {place}", "{mob} {percent} ({k} sur {n}) · {place}", "{mob} {percent} ({k} de {n}) · {place}", "{mob} {percent} ({k} de {n}) · {place}", "{mob} {percent} ({k} su {n}) · {place}", "{mob} {percent} ({k} из {n}) • {place}", "{mob} {percent} ({n}회 중 {k}회) · {place}", "{mob} {percent}（{n} 次中 {k} 次） · {place}", "{mob} {percent}（{n} 次中 {k} 次） · {place}")
add("Unknown mob", "Unbekannter Gegner", "Monstre inconnu", "Enemigo desconocido", "Inimigo desconhecido", "Nemico sconosciuto", "Неизвестный противник", "알 수 없는 몬스터", "未知怪物", "未知怪物")
add("and {n} more", "und weitere: {n}", "et {n} de plus", "y {n} más", "e mais {n}", "e {n} in più", "и ещё {n}", "외 {n}마리", "还有 {n} 个", "還有 {n} 個")

-- Core.lua
add("AM", "AM", "AM", "a. m.", "AM", "AM", "AM", "오전", "上午", "上午")
add("PM", "PM", "PM", "p. m.", "PM", "PM", "PM", "오후", "下午", "下午")
add("{hour}:%M {ampm}", "{hour}:%M {ampm}", "{hour}:%M {ampm}", "{hour}:%M {ampm}", "{hour}:%M {ampm}", "{hour}:%M {ampm}", "{hour}:%M {ampm}", "{ampm} {hour}:%M", "{ampm} {hour}:%M", "{ampm} {hour}:%M")
add("{hour} {ampm}", "{hour} {ampm}", "{hour} {ampm}", "{hour} {ampm}", "{hour} {ampm}", "{hour} {ampm}", "{hour} {ampm}", "{ampm} {hour}시", "{ampm} {hour}点", "{ampm} {hour}點")
add("Jan", "Jan.", "janv.", "ene", "jan", "gen", "янв.", "1월", "1月", "1月")
add("Feb", "Feb.", "févr.", "feb", "fev", "feb", "февр.", "2월", "2月", "2月")
add("Mar", "März", "mars", "mar", "mar", "mar", "мар.", "3월", "3月", "3月")
add("Apr", "Apr.", "avr.", "abr", "abr", "apr", "апр.", "4월", "4月", "4月")
add("May", "Mai", "mai", "may", "mai", "mag", "мая", "5월", "5月", "5月")
add("Jun", "Juni", "juin", "jun", "jun", "giu", "июн.", "6월", "6月", "6月")
add("Jul", "Juli", "juil.", "jul", "jul", "lug", "июл.", "7월", "7月", "7月")
add("Aug", "Aug.", "août", "ago", "ago", "ago", "авг.", "8월", "8月", "8月")
add("Sep", "Sept.", "sept.", "sept", "set", "set", "сент.", "9월", "9月", "9月")
add("Oct", "Okt.", "oct.", "oct", "out", "ott", "окт.", "10월", "10月", "10月")
add("Nov", "Nov.", "nov.", "nov", "nov", "nov", "нояб.", "11월", "11月", "11月")
add("Dec", "Dez.", "déc.", "dic", "dez", "dic", "дек.", "12월", "12月", "12月")

-- Events.lua
add("Coffer probe: on", "Coffer probe: an", "Coffer probe : activé", "Coffer probe: activado", "Coffer probe: ativado", "Coffer probe: attivato", "Coffer probe: включено", "Coffer probe: 켜짐", "Coffer probe：已开启", "Coffer probe：已開啟")
add("Coffer: to report a problem, install or update Snag. It makes a report to paste at bugs.chrissiena.com.", "Coffer: Um ein Problem zu melden, installiere oder aktualisiere Snag. Es erstellt einen Bericht, den du auf bugs.chrissiena.com einfügst.", "Coffer : pour signaler un problème, installez ou mettez à jour Snag. Il crée un rapport à coller sur bugs.chrissiena.com.", "Coffer: para informar de un problema, instala o actualiza Snag. Crea un informe para pegarlo en bugs.chrissiena.com.", "Coffer: para relatar um problema, instale ou atualize o Snag. Ele cria um relatório para colar em bugs.chrissiena.com.", "Coffer: per segnalare un problema, installa o aggiorna Snag. Crea una segnalazione da incollare su bugs.chrissiena.com.", "Coffer: чтобы сообщить о проблеме, установите или обновите Snag. Он создаёт отчёт, который нужно вставить на bugs.chrissiena.com.", "Coffer: 문제를 신고하려면 Snag를 설치하거나 업데이트하세요. Snag가 bugs.chrissiena.com에 붙여 넣을 보고서를 만들어 줍니다.", "Coffer：要报告问题，请安装或更新 Snag。它会生成一份报告，供你粘贴到 bugs.chrissiena.com。", "Coffer：要回報問題，請安裝或更新 Snag。它會產生一份報告，供你貼到 bugs.chrissiena.com。")
add("{addon} was written in English, and its translations are new. If any wording reads wrong, please report it with the window's {button} button or {cmd}.", "{addon} wurde auf Englisch geschrieben, und seine Übersetzungen sind neu. Wenn dir eine Formulierung falsch vorkommt, melde sie bitte über die Schaltfläche „{button}“ im Fenster oder mit {cmd}.", "{addon} a été écrit en anglais et ses traductions sont récentes. Si une formulation vous semble incorrecte, signalez-la avec le bouton « {button} » de la fenêtre ou avec {cmd}.", "{addon} se escribió en inglés y sus traducciones son nuevas. Si algún texto te parece incorrecto, infórmalo con el botón «{button}» de la ventana o con {cmd}.", "O {addon} foi escrito em inglês e suas traduções são novas. Se algum texto parecer errado, relate-o com o botão “{button}” da janela ou com {cmd}.", "{addon} è stato scritto in inglese e le sue traduzioni sono nuove. Se qualche testo ti sembra sbagliato, segnalalo con il pulsante «{button}» della finestra o con {cmd}.", "Аддон {addon} написан на английском, и его переводы ещё новые. Если какая-то формулировка кажется неверной, сообщите о ней кнопкой «{button}» в окне или командой {cmd}.", "{addon} 애드온은 영어로 작성되었으며 번역은 새로 추가되었습니다. 어색한 문구가 있으면 창의 '{button}' 버튼이나 {cmd} 명령어로 신고해 주세요.", "{addon} 原本以英文编写，翻译是新加入的。如果发现措辞不当，请用窗口中的“{button}”按钮或 {cmd} 报告。", "{addon} 原本以英文撰寫，翻譯是新加入的。如果發現措辭不當，請用視窗中的「{button}」按鈕或 {cmd} 回報。")
add("Coffer probe: off", "Coffer probe: aus", "Coffer probe : désactivé", "Coffer probe: desactivado", "Coffer probe: desativado", "Coffer probe: disattivato", "Coffer probe: выключено", "Coffer probe: 꺼짐", "Coffer probe：已关闭", "Coffer probe：已關閉")
add("{addon} commands:", "{addon}-Befehle:", "Commandes de {addon} :", "Comandos de {addon}:", "Comandos do {addon}:", "Comandi di {addon}:", "Команды {addon}:", "{addon} 명령어:", "{addon} 命令：", "{addon} 指令：")
add("{cmd} - show or hide the window", "{cmd} - Fenster ein- oder ausblenden", "{cmd} - afficher ou masquer la fenêtre", "{cmd} - mostrar u ocultar la ventana", "{cmd} - mostrar ou ocultar a janela", "{cmd} - mostrare o nascondere la finestra", "{cmd} - показать или скрыть окно", "{cmd} - 창 표시 또는 숨기기", "{cmd} - 显示或隐藏窗口", "{cmd} - 顯示或隱藏視窗")
add("{cmd} - count gold moved to this character as a transfer", "{cmd} - Gold, das an diesen Charakter geht, als Transfer zählen", "{cmd} - compter l'or envoyé à ce personnage comme un transfert", "{cmd} - contar el oro enviado a ese personaje como transferencia", "{cmd} - contar o ouro enviado a esse personagem como transferência", "{cmd} - contare l'oro inviato a quel personaggio come trasferimento", "{cmd} - считать золото, отправленное этому персонажу, переводом", "{cmd} - 해당 캐릭터에게 보낸 골드를 이체로 계산", "{cmd} - 将转给该角色的金币计为转账", "{cmd} - 將轉給該角色的金幣計為轉帳")
add("{cmd} - forget an alt", "{cmd} - einen Twink vergessen", "{cmd} - oublier un reroll", "{cmd} - olvidar un alter", "{cmd} - esquecer um alt", "{cmd} - dimenticare un alt", "{cmd} - забыть твинка", "{cmd} - 부캐 등록 해제", "{cmd} - 移除小号", "{cmd} - 移除分身")
add("{cmd} - list known alts", "{cmd} - bekannte Twinks auflisten", "{cmd} - lister les rerolls connus", "{cmd} - listar los alters conocidos", "{cmd} - listar os alts conhecidos", "{cmd} - elencare gli alt conosciuti", "{cmd} - список известных твинков", "{cmd} - 등록된 부캐 목록 보기", "{cmd} - 列出已知小号", "{cmd} - 列出已知分身")
add("{cmd} - put the window back in the middle", "{cmd} - Fenster wieder in die Mitte setzen", "{cmd} - remettre la fenêtre au centre", "{cmd} - devolver la ventana al centro", "{cmd} - colocar a janela de volta no centro", "{cmd} - riportare la finestra al centro", "{cmd} - вернуть окно в центр", "{cmd} - 창을 가운데로 되돌리기", "{cmd} - 将窗口移回中央", "{cmd} - 將視窗移回中央")
add("{cmd} - show or hide the minimap button", "{cmd} - Minikartensymbol ein- oder ausblenden", "{cmd} - afficher ou masquer le bouton de la minicarte", "{cmd} - mostrar u ocultar el botón del minimapa", "{cmd} - mostrar ou ocultar o botão do minimapa", "{cmd} - mostrare o nascondere il pulsante della minimappa", "{cmd} - показать или скрыть кнопку у миникарты", "{cmd} - 미니맵 버튼 표시 또는 숨기기", "{cmd} - 显示或隐藏小地图按钮", "{cmd} - 顯示或隱藏小地圖按鈕")
add("{cmd} - open Coffer's settings (also {others})", "{cmd} - Coffer-Einstellungen öffnen (auch {others})", "{cmd} - ouvrir les paramètres de Coffer (aussi {others})", "{cmd} - abrir los ajustes de Coffer (también {others})", "{cmd} - abrir as configurações do Coffer (também {others})", "{cmd} - aprire le impostazioni di Coffer (anche {others})", "{cmd} - открыть настройки Coffer (также {others})", "{cmd} - Coffer 설정 열기 (다른 명령어: {others})", "{cmd} - 打开 Coffer 设置（也可用 {others}）", "{cmd} - 開啟 Coffer 設定（也可用 {others}）")
add("{cmd} - report something Coffer got wrong (needs Snag)", "{cmd} - etwas melden, das Coffer falsch erfasst hat (braucht Snag)", "{cmd} - signaler une erreur de Coffer (nécessite Snag)", "{cmd} - informar de algo que Coffer hizo mal (requiere Snag)", "{cmd} - relatar algo que o Coffer errou (requer o Snag)", "{cmd} - segnalare qualcosa che Coffer ha sbagliato (richiede Snag)", "{cmd} - сообщить об ошибке Coffer (нужен Snag)", "{cmd} - Coffer가 잘못 기록한 내용 신고 (Snag 필요)", "{cmd} - 报告 Coffer 出错的地方（需要 Snag）", "{cmd} - 回報 Coffer 出錯的地方（需要 Snag）")
add("{cmd} - debug output for loot and money events (stays on until turned off)", "{cmd} - Debug-Ausgabe für Beute- und Geldereignisse (bleibt an, bis du sie ausschaltest)", "{cmd} - messages de débogage pour le butin et l'argent (restent actifs jusqu'à ce que vous les désactiviez)", "{cmd} - mensajes de depuración de botín y dinero (siguen activos hasta que los desactives)", "{cmd} - mensagens de depuração de saque e dinheiro (ficam ativas até você desativá-las)", "{cmd} - messaggi di debug per bottino e denaro (restano attivi finché non li disattivi)", "{cmd} - отладочные сообщения о добыче и деньгах (работают, пока вы их не выключите)", "{cmd} - 전리품 및 골드 이벤트 디버그 출력 (끌 때까지 유지)", "{cmd} - 拾取和金钱事件的调试输出（关闭前一直开启）", "{cmd} - 拾取和金錢事件的除錯輸出（關閉前一直開啟）")
add("{cmd} - this list", "{cmd} - diese Liste", "{cmd} - cette liste", "{cmd} - esta lista", "{cmd} - esta lista", "{cmd} - questo elenco", "{cmd} - этот список", "{cmd} - 이 목록", "{cmd} - 显示此列表", "{cmd} - 顯示此清單")
add("Coffer: text language back to the game's own. Type {cmd} to see it.", "Coffer: Textsprache wieder wie im Spiel. Gib {cmd} ein, um sie zu sehen.", "Coffer : la langue du texte redevient celle du jeu. Tapez {cmd} pour la voir.", "Coffer: el idioma del texto vuelve a ser el del juego. Escribe {cmd} para verlo.", "Coffer: o idioma do texto voltou a ser o do jogo. Digite {cmd} para vê-lo.", "Coffer: la lingua del testo torna a essere quella del gioco. Digita {cmd} per vederla.", "Coffer: язык текста снова как в игре. Введите {cmd}, чтобы увидеть его.", "Coffer: 텍스트 언어를 게임 언어로 되돌렸습니다. 확인하려면 {cmd} 명령어를 입력하세요.", "Coffer：文字语言已恢复为游戏语言。输入 {cmd} 即可看到。", "Coffer：文字語言已恢復為遊戲語言。輸入 {cmd} 即可看到。")
add("Coffer: unknown language code {code}. Codes: {codes}.", "Coffer: Unbekannter Sprachcode {code}. Codes: {codes}.", "Coffer : code de langue inconnu {code}. Codes : {codes}.", "Coffer: código de idioma desconocido {code}. Códigos: {codes}.", "Coffer: código de idioma desconhecido {code}. Códigos: {codes}.", "Coffer: codice lingua sconosciuto {code}. Codici: {codes}.", "Coffer: неизвестный код языка {code}. Коды: {codes}.", "Coffer: 알 수 없는 언어 코드: {code}. 사용할 수 있는 코드: {codes}.", "Coffer：未知的语言代码 {code}。可用代码：{codes}。", "Coffer：未知的語言代碼 {code}。可用代碼：{codes}。")
add("Coffer: text language set to {code}. Type {cmd} to see it.", "Coffer: Textsprache auf {code} gesetzt. Gib {cmd} ein, um sie zu sehen.", "Coffer : langue du texte réglée sur {code}. Tapez {cmd} pour la voir.", "Coffer: idioma del texto cambiado a {code}. Escribe {cmd} para verlo.", "Coffer: idioma do texto definido como {code}. Digite {cmd} para vê-lo.", "Coffer: lingua del testo impostata su {code}. Digita {cmd} per vederla.", "Coffer: выбран язык текста {code}. Введите {cmd}, чтобы увидеть его.", "Coffer: 텍스트 언어 설정: {code}. 확인하려면 {cmd} 명령어를 입력하세요.", "Coffer：文字语言已设为 {code}。输入 {cmd} 即可看到。", "Coffer：文字語言已設為 {code}。輸入 {cmd} 即可看到。")
add("Coffer: the minimap button is not available.", "Coffer: Das Minikartensymbol ist nicht verfügbar.", "Coffer : le bouton de la minicarte n'est pas disponible.", "Coffer: el botón del minimapa no está disponible.", "Coffer: o botão do minimapa não está disponível.", "Coffer: il pulsante della minimappa non è disponibile.", "Coffer: кнопка у миникарты недоступна.", "Coffer: 미니맵 버튼을 사용할 수 없습니다.", "Coffer：小地图按钮不可用。", "Coffer：小地圖按鈕無法使用。")
add("Coffer: minimap button shown.", "Coffer: Minikartensymbol eingeblendet.", "Coffer : bouton de la minicarte affiché.", "Coffer: botón del minimapa visible.", "Coffer: botão do minimapa visível.", "Coffer: pulsante della minimappa visibile.", "Coffer: кнопка у миникарты показана.", "Coffer: 미니맵 버튼을 표시했습니다.", "Coffer：已显示小地图按钮。", "Coffer：已顯示小地圖按鈕。")
add("Coffer: minimap button hidden.", "Coffer: Minikartensymbol ausgeblendet.", "Coffer : bouton de la minicarte masqué.", "Coffer: botón del minimapa oculto.", "Coffer: botão do minimapa oculto.", "Coffer: pulsante della minimappa nascosto.", "Coffer: кнопка у миникарты скрыта.", "Coffer: 미니맵 버튼을 숨겼습니다.", "Coffer：已隐藏小地图按钮。", "Coffer：已隱藏小地圖按鈕。")
add("Coffer: settings aren't available on this client.", "Coffer: Die Einstellungen sind in diesem Client nicht verfügbar.", "Coffer : les paramètres ne sont pas disponibles sur ce client.", "Coffer: los ajustes no están disponibles en este cliente.", "Coffer: as configurações não estão disponíveis neste cliente.", "Coffer: le impostazioni non sono disponibili su questo client.", "Coffer: настройки недоступны в этом клиенте.", "Coffer: 이 클라이언트에서는 설정을 사용할 수 없습니다.", "Coffer：此客户端无法使用设置。", "Coffer：此用戶端無法使用設定。")
add("Coffer: {name} added to your alts.", "Coffer: {name} zu deiner Twinkliste hinzugefügt.", "Coffer : {name} est maintenant dans votre liste de rerolls.", "Coffer: {name} se añadió a tu lista de alters.", "Coffer: {name} agora está na sua lista de alts.", "Coffer: {name} ora è nella tua lista di alt.", "Coffer: персонаж {name} добавлен в список твинков.", "Coffer: {name} 캐릭터를 부캐 목록에 추가했습니다.", "Coffer：已将 {name} 加入小号列表。", "Coffer：已將 {name} 加入分身清單。")
add("Coffer: usage {cmd}", "Coffer: Verwendung: {cmd}", "Coffer : utilisation : {cmd}", "Coffer: uso: {cmd}", "Coffer: uso: {cmd}", "Coffer: uso: {cmd}", "Coffer: использование: {cmd}", "Coffer: 사용법: {cmd}", "Coffer：用法：{cmd}", "Coffer：用法：{cmd}")
add("Coffer: {name} removed from your alts.", "Coffer: {name} von deiner Twinkliste entfernt.", "Coffer : {name} n'est plus dans votre liste de rerolls.", "Coffer: {name} se quitó de tu lista de alters.", "Coffer: {name} não está mais na sua lista de alts.", "Coffer: {name} non è più nella tua lista di alt.", "Coffer: персонаж {name} удалён из списка твинков.", "Coffer: {name} 캐릭터를 부캐 목록에서 삭제했습니다.", "Coffer：已将 {name} 从小号列表中移除。", "Coffer：已將 {name} 從分身清單中移除。")
add("Coffer: {name} is not on your alt list.", "Coffer: {name} steht nicht auf deiner Twinkliste.", "Coffer : {name} n'est pas dans votre liste de rerolls.", "Coffer: {name} no está en tu lista de alters.", "Coffer: {name} não está na sua lista de alts.", "Coffer: {name} non è nella tua lista di alt.", "Coffer: персонажа {name} нет в списке твинков.", "Coffer: {name} 캐릭터는 부캐 목록에 없습니다.", "Coffer：{name} 不在你的小号列表中。", "Coffer：{name} 不在你的分身清單中。")
add("Coffer: {n} alt(s): {list}", "Coffer: Twinks ({n}): {list}", "Coffer : rerolls ({n}) : {list}", "Coffer: alters ({n}): {list}", "Coffer: alts ({n}): {list}", "Coffer: alt ({n}): {list}", "Coffer: твинки ({n}): {list}", "Coffer: 부캐 ({n}): {list}", "Coffer：小号（{n}）：{list}", "Coffer：分身（{n}）：{list}")
add("none", "keine", "aucun", "ninguno", "nenhum", "nessuno", "нет", "없음", "无", "無")
add("Coffer: window size and position reset.", "Coffer: Fenstergröße und -position zurückgesetzt.", "Coffer : taille et position de la fenêtre réinitialisées.", "Coffer: tamaño y posición de la ventana restablecidos.", "Coffer: tamanho e posição da janela redefinidos.", "Coffer: dimensioni e posizione della finestra ripristinate.", "Coffer: размер и положение окна сброшены.", "Coffer: 창 크기와 위치를 초기화했습니다.", "Coffer：已重置窗口大小和位置。", "Coffer：已重設視窗大小和位置。")

-- Hooks.lua
add("{low} to {high}", "{low} bis {high}", "de {low} à {high}", "de {low} a {high}", "de {low} a {high}", "da {low} a {high}", "от {low} до {high}", "{low}~{high}", "{low} 至 {high}", "{low} 至 {high}")
add("(listed at {price} each)", "(eingestellt zu {price} je Stück)", "(prix de mise en vente : {price} l'unité)", "(precio en subasta: {price} cada uno)", "(preço no leilão: {price} cada)", "(prezzo d'asta: {price} ciascuno)", "(цена на аукционе: {price} за шт.)", "(경매장 등록가: 개당 {price})", "（上架价格：每件 {price}）", "（上架價格：每件 {price}）")
add("(listed at {price})", "(eingestellt zu {price})", "(prix de mise en vente : {price})", "(precio en subasta: {price})", "(preço no leilão: {price})", "(prezzo d'asta: {price})", "(цена на аукционе: {price})", "(경매장 등록가: {price})", "（上架价格：{price}）", "（上架價格：{price}）")

-- Options.lua
add("None ({example})", "Keines ({example})", "Aucun ({example})", "Ninguno ({example})", "Nenhum ({example})", "Nessuno ({example})", "Нет ({example})", "없음 ({example})", "无（{example}）", "無（{example}）")
add("Comma ({example})", "Komma ({example})", "Virgule ({example})", "Coma ({example})", "Vírgula ({example})", "Virgola ({example})", "Запятая ({example})", "쉼표 ({example})", "逗号（{example}）", "逗號（{example}）")
add("Period ({example})", "Punkt ({example})", "Point ({example})", "Punto ({example})", "Ponto ({example})", "Punto ({example})", "Точка ({example})", "마침표 ({example})", "句点（{example}）", "句點（{example}）")
add("Space ({example})", "Leerzeichen ({example})", "Espace ({example})", "Espacio ({example})", "Espaço ({example})", "Spazio ({example})", "Пробел ({example})", "공백 ({example})", "空格（{example}）", "空格（{example}）")
add("Apostrophe ({example})", "Apostroph ({example})", "Apostrophe ({example})", "Apóstrofo ({example})", "Apóstrofo ({example})", "Apostrofo ({example})", "Апостроф ({example})", "아포스트로피 ({example})", "撇号（{example}）", "撇號（{example}）")
add("Game's own ({example})", "Wie im Spiel ({example})", "Celui du jeu ({example})", "El del juego ({example})", "O do jogo ({example})", "Quello del gioco ({example})", "Как в игре ({example})", "게임 기본값 ({example})", "游戏默认（{example}）", "遊戲預設（{example}）")
add("Delete all of Coffer's data for {name}?\nIts sessions and totals leave All characters too. What your other characters sold stays with them, except older sales Coffer counted where the items were picked up, which go with it. It also leaves your alt list. This can't be undone.", "Alle Coffer-Daten für {name} löschen?\nDie Sitzungen und Summen dieses Charakters verschwinden auch aus „Alle Charaktere“. Was deine anderen Charaktere verkauft haben, bleibt bei ihnen, außer älteren Verkäufen, die Coffer dort gezählt hat, wo die Gegenstände erhalten wurden: Diese werden mitgelöscht. Der Charakter wird auch von deiner Twinkliste entfernt. Das kann nicht rückgängig gemacht werden.", "Supprimer toutes les données de Coffer pour {name} ?\nSes sessions et ses totaux disparaissent aussi de « Tous les personnages ». Ce que vos autres personnages ont vendu leur reste, sauf les anciennes ventes que Coffer a comptées là où les objets ont été obtenus : elles sont supprimées avec lui. Il est aussi retiré de votre liste de rerolls. Cette action est irréversible.", "¿Eliminar todos los datos de Coffer de {name}?\nSus sesiones y totales también desaparecen de «Todos los personajes». Lo que vendieron tus otros personajes se queda con ellos, salvo las ventas antiguas que Coffer contó donde se obtuvieron los objetos, que se eliminan con él. También sale de tu lista de alters. Esto no se puede deshacer.", "Excluir todos os dados do Coffer de {name}?\nAs sessões e os totais desse personagem também saem de “Todos os personagens”. O que seus outros personagens venderam fica com eles, exceto as vendas antigas que o Coffer contou onde os itens foram obtidos, que são excluídas junto com ele. Ele também sai da sua lista de alts. Isso não pode ser desfeito.", "Eliminare tutti i dati di Coffer per {name}?\nLe sue sessioni e i suoi totali spariscono anche da «Tutti i personaggi». Ciò che hanno venduto gli altri tuoi personaggi resta a loro, tranne le vendite più vecchie che Coffer ha contato dove gli oggetti sono stati ottenuti, che vengono eliminate con lui. Viene rimosso anche dalla tua lista di alt. L'operazione non può essere annullata.", "Удалить все данные Coffer для {name}?\nСеансы и итоги этого персонажа исчезнут и из режима «Все персонажи». Проданное другими вашими персонажами останется у них, кроме старых продаж, учтённых Coffer там, где были получены предметы: они удаляются вместе с ним. Персонаж также будет удалён из списка твинков. Это действие нельзя отменить.", "{name} 캐릭터의 Coffer 데이터를 모두 삭제할까요?\n이 캐릭터의 세션과 합계는 '모든 캐릭터'에서도 사라집니다. 다른 캐릭터가 판매한 내역은 그대로 남지만, 이 캐릭터가 획득한 아이템이라서 Coffer가 이 캐릭터에 기록한 이전 판매는 함께 삭제됩니다. 부캐 목록에서도 제거됩니다. 이 작업은 되돌릴 수 없습니다.", "删除 {name} 的所有 Coffer 数据？\n该角色的游戏记录和总计也会从“所有角色”中移除。你其他角色卖出的东西仍归他们，但因物品由该角色拾取而被 Coffer 记在该角色身上的较早销售会一并删除。该角色也会从你的小号列表中移除。此操作无法撤销。", "刪除 {name} 的所有 Coffer 資料？\n該角色的遊戲紀錄和總計也會從「所有角色」中移除。你其他角色賣出的東西仍歸他們，但因物品由該角色拾取而被 Coffer 記在該角色身上的較早銷售會一併刪除。該角色也會從你的分身清單中移除。此操作無法復原。")
add("Delete", "Löschen", "Supprimer", "Eliminar", "Excluir", "Elimina", "Удалить", "삭제", "删除", "刪除")
add("Cancel", "Abbrechen", "Annuler", "Cancelar", "Cancelar", "Annulla", "Отмена", "취소", "取消", "取消")
add("Show minimap button", "Minikartensymbol anzeigen", "Afficher le bouton de la minicarte", "Mostrar el botón del minimapa", "Mostrar o botão do minimapa", "Mostra il pulsante della minimappa", "Показывать кнопку у миникарты", "미니맵 버튼 표시", "显示小地图按钮", "顯示小地圖按鈕")
add("With my guild", "Mit meiner Gilde", "Avec ma guilde", "Con mi hermandad", "Com minha guilda", "Con la mia gilda", "Моей гильдии", "내 길드원", "与我的公会成员", "與我的公會成員")
add("With my friends", "Mit meinen Freunden", "Avec mes amis", "Con mis amigos", "Com meus amigos", "Con i miei amici", "Моим друзьям", "내 친구", "与我的好友", "與我的好友")
add("With my Battle.net friends", "Mit meinen Battle.net-Freunden", "Avec mes amis Battle.net", "Con mis amigos de Battle.net", "Com meus amigos do Battle.net", "Con i miei amici Battle.net", "Моим друзьям по Battle.net", "내 Battle.net 친구", "与我的战网好友", "與我的 Battle.net 好友")
add("Share my farming rates on the leaderboard", "Mein Gold pro Stunde beim Farmen auf der Rangliste teilen", "Partager mes gains horaires de farm dans le classement", "Compartir mis ganancias por hora de farmeo en el ranking", "Compartilhar meus ganhos por hora de farm no ranking", "Condividi i miei guadagni orari di farm in classifica", "Отправлять мой доход в час для рейтинга", "순위표에 내 파밍 시간당 수입 공유", "在排行榜上分享我的刷金每小时收入", "在排行榜上分享我的刷金每小時收入")
add("Show them again", "Wieder anzeigen", "Les réafficher", "Volver a mostrarlos", "Mostrar de novo", "Mostrali di nuovo", "Показать снова", "다시 표시", "重新显示", "重新顯示")
add("Coffer {version}", "Coffer {version}", "Coffer {version}", "Coffer {version}", "Coffer {version}", "Coffer {version}", "Coffer {version}", "Coffer {version}", "Coffer {version}", "Coffer {version}")
add("Thousands separator", "Tausendertrennzeichen", "Séparateur de milliers", "Separador de miles", "Separador de milhar", "Separatore delle migliaia", "Разделитель тысяч", "천 단위 구분 기호", "千位分隔符", "千位分隔符號")
add("Use a 12-hour clock (9:05 PM)", "12-Stunden-Uhr verwenden (9:05 PM)", "Utiliser l'horloge 12 heures (9:05 PM)", "Usar reloj de 12 horas (9:05 p. m.)", "Usar relógio de 12 horas (9:05 PM)", "Usa l'orologio a 12 ore (9:05 PM)", "12-часовой формат времени (9:05 PM)", "12시간제 사용 (오후 9:05)", "使用 12 小时制（下午 9:05）", "使用 12 小時制（下午 9:05）")
add("Show realm time instead of this computer's", "Realmzeit statt der Zeit dieses Computers anzeigen", "Afficher l'heure du royaume plutôt que celle de cet ordinateur", "Mostrar la hora del reino en lugar de la de este ordenador", "Mostrar o horário do reino em vez do deste computador", "Mostra l'ora del reame invece di quella di questo computer", "Показывать время игрового мира вместо времени этого компьютера", "이 컴퓨터 시간 대신 서버 시간 표시", "显示服务器时间而非本机时间", "顯示伺服器時間而非本機時間")
add("Reset window size and position", "Fenstergröße und -position zurücksetzen", "Réinitialiser la taille et la position de la fenêtre", "Restablecer tamaño y posición de la ventana", "Redefinir tamanho e posição da janela", "Ripristina dimensioni e posizione della finestra", "Сбросить размер и положение окна", "창 크기 및 위치 초기화", "重置窗口大小和位置", "重設視窗大小和位置")
add("Characters", "Charaktere", "Personnages", "Personajes", "Personagens", "Personaggi", "Персонажи", "캐릭터", "角色", "角色")
add("Delete a character's Coffer data, for characters you renamed or deleted.", "Lösche die Coffer-Daten eines Charakters, den du umbenannt oder gelöscht hast.", "Supprimez les données de Coffer d'un personnage que vous avez renommé ou supprimé.", "Elimina los datos de Coffer de un personaje que hayas renombrado o eliminado.", "Exclua os dados do Coffer de um personagem que você renomeou ou excluiu.", "Elimina i dati di Coffer di un personaggio che hai rinominato o eliminato.", "Удалите данные Coffer персонажа, которого вы переименовали или удалили.", "이름을 바꾸거나 삭제한 캐릭터의 Coffer 데이터를 삭제합니다.", "删除已改名或已删除角色的 Coffer 数据。", "刪除已改名或已刪除角色的 Coffer 資料。")
add("{name} (logged in)", "{name} (eingeloggt)", "{name} (en jeu)", "{name} (en juego)", "{name} (em jogo)", "{name} (in gioco)", "{name} (в игре)", "{name} (접속 중)", "{name}（当前登录）", "{name}（目前登入）")
add("Sends your characters' class, level and 30-day time and gold for each farming activity and zone to your guild and online friends who use Coffer. Never your gold, your items or your alts' names.", "Sendet Klasse, Stufe sowie Zeit und Gold der letzten 30 Tage je Farmaktivität und Gebiet deiner Charaktere an deine Gilde und deine Online-Freunde, die Coffer nutzen. Niemals dein Gold, deine Gegenstände oder die Namen deiner Twinks.", "Envoie la classe, le niveau, ainsi que le temps et l'or sur 30 jours par activité de farm et par zone de vos personnages à votre guilde et à vos amis en ligne qui utilisent Coffer. Jamais votre or, vos objets ni les noms de vos rerolls.", "Envía la clase, el nivel y el tiempo y el oro de 30 días por actividad de farmeo y zona de tus personajes a tu hermandad y a tus amigos conectados que usan Coffer. Nunca tu oro, tus objetos ni los nombres de tus alters.", "Envia a classe, o nível e o tempo e o ouro de 30 dias por atividade de farm e zona dos seus personagens para a sua guilda e os seus amigos on-line que usam o Coffer. Nunca o seu ouro, os seus itens ou os nomes dos seus alts.", "Invia classe, livello e tempo e oro degli ultimi 30 giorni per ogni attività di farm e zona dei tuoi personaggi alla tua gilda e ai tuoi amici online che usano Coffer. Mai il tuo oro, i tuoi oggetti o i nomi dei tuoi alt.", "Отправляет класс, уровень, а также время и золото за 30 дней по каждому занятию и зоне ваших персонажей вашей гильдии и друзьям в сети, у которых есть Coffer. Никогда не отправляет ваше золото, предметы или имена твинков.", "캐릭터의 직업, 레벨, 그리고 파밍 활동과 지역별 30일간의 시간과 골드를 Coffer를 사용하는 길드원과 접속 중인 친구에게 보냅니다. 보유 골드, 아이템, 부캐 이름은 절대 보내지 않습니다.", "将你角色的职业、等级以及每项刷金活动和区域最近 30 天的时间和金币，发送给使用 Coffer 的公会成员和在线好友。绝不发送你的金币总数、物品或小号名字。", "將你角色的職業、等級以及每項刷金活動和區域最近 30 天的時間和金幣，傳送給使用 Coffer 的公會成員和線上好友。絕不傳送你的金幣總數、物品或分身名字。")
add("Hidden players: {count}", "Ausgeblendete Spieler: {count}", "Joueurs masqués : {count}", "Jugadores ocultos: {count}", "Jogadores ocultos: {count}", "Giocatori nascosti: {count}", "Скрытые игроки: {count}", "숨긴 플레이어: {count}", "已隐藏的玩家：{count}", "已隱藏的玩家：{count}")
add("Coffer: settings can't open in combat.", "Coffer: Die Einstellungen können im Kampf nicht geöffnet werden.", "Coffer : impossible d'ouvrir les paramètres en combat.", "Coffer: no se pueden abrir los ajustes en combate.", "Coffer: não é possível abrir as configurações em combate.", "Coffer: impossibile aprire le impostazioni in combattimento.", "Coffer: настройки нельзя открыть в бою.", "Coffer: 전투 중에는 설정을 열 수 없습니다.", "Coffer：战斗中无法打开设置。", "Coffer：戰鬥中無法開啟設定。")

Locale.Use(GetLocale and GetLocale())
