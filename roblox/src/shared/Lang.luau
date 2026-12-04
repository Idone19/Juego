-- ─────────────────────────────────────────────────────────────
-- IDIOMAS: inglés (predeterminado), español, portugués y japonés.
-- Cada frase del juego se busca por su texto en japonés (como estaba escrito
-- antes) y devuelve la traducción del idioma elegido. Lang.t("%d 歩", 12)
-- -> "12 steps". Si una frase no está en la lista, se muestra tal cual.
-- ─────────────────────────────────────────────────────────────
local Lang = {}

Lang.ORDER = { "en", "es", "pt", "ja" }
Lang.NAMES = { en = "English", es = "Español", pt = "Português", ja = "日本語" }
Lang.DEFAULT = "en"
Lang.current = Lang.DEFAULT

local listeners = {}

-- [japonés] = { en, es, pt }
local S = {
	-- ── HUD ──
	["%d 歩"] = { "%d steps", "%d pasos", "%d passos" },
	["0 歩"] = { "0 steps", "0 pasos", "0 passos" },
	["後ろ！"] = { "Behind!", "¡Atrás!", "Atrás!" },
	["前"] = { "Ahead", "Adelante", "Frente" },
	["（%s）"] = { " (%s)", " (%s)", " (%s)" },
	["%sを拾った"] = { "Picked up: %s", "Recogiste: %s", "Você pegou: %s" },
	["%sを手に入れた"] = { "You got: %s", "Conseguiste: %s", "Você conseguiu: %s" },
	["%sはもう持っている"] = { "You already have: %s", "Ya tenés: %s", "Você já tem: %s" },
	["%sを取る"] = { "Take %s", "Agarrar %s", "Pegar %s" },
	["%sを拾う"] = { "Pick up %s", "Recoger %s", "Pegar %s" },
	["照らし続けろ… %d"] = { "Keep it lit… %d", "Seguí alumbrando… %d", "Continue iluminando… %d" },
	["照らせ！"] = { "Light it!", "¡Alumbralo!", "Ilumine!" },
	["店員"] = { "Clerk", "Vendedor", "Atendente" },
	["W  でもう一度廊下へ"] = { "W  back to the corridor", "W  volver al pasillo", "W  voltar ao corredor" },
	["M  メニュー"] = { "M  menu", "M  menú", "M  menu" },
	["盾が 攻撃を 防いだ…… 盾は 壊れた"] = {
		"The shield blocked the attack… the shield broke",
		"El escudo frenó el ataque… el escudo se rompió",
		"O escudo bloqueou o ataque… o escudo quebrou",
	},
	["廊下に見つかった"] = { "The corridor found you", "El pasillo te encontró", "O corredor te encontrou" },
	["開かない。鍵を持っていない。"] = { "It won't open. You don't have the key.", "No abre. No tenés la llave.", "Não abre. Você não tem a chave." },
	["鍵を使った"] = { "You used the key", "Usaste la llave", "Você usou a chave" },
	["鍵なしで来るべきではなかった"] = {
		"You shouldn't have come without the key",
		"No tendrías que haber venido sin la llave",
		"Você não devia ter vindo sem a chave",
	},
	["休憩"] = { "BREAK", "DESCANSO", "PAUSA" },
	["Space  スキップ"] = { "Space  skip", "Espacio  saltar", "Espaço  pular" },
	["E  閉じる"] = { "E  close", "E  cerrar", "E  fechar" },
	["鍵がかかっている。"] = { "It's locked.", "Está cerrada con llave.", "Está trancada." },
	["従業員の鍵を使った"] = { "You used the staff key", "Usaste la llave de empleados", "Você usou a chave dos funcionários" },
	["いらっしゃいませ :)"] = { "Welcome :)", "Bienvenido :)", "Bem-vindo :)" },
	["店を出る"] = { "Leave the shop", "Salir de la tienda", "Sair da loja" },
	["話す"] = { "Talk", "Hablar", "Falar" },
	["店に戻る"] = { "Back to the shop", "Volver a la tienda", "Voltar à loja" },
	["従業員の鍵で 開ける"] = { "Open with the staff key", "Abrir con la llave de empleados", "Abrir com a chave dos funcionários" },
	["関係者以外立入禁止"] = { "Staff only", "Solo personal autorizado", "Somente funcionários" },
	["調べる"] = { "Inspect", "Mirar", "Examinar" },
	["警告"] = { "WARNING", "ADVERTENCIA", "AVISO" },
	["近くに 何かが いる（%d）"] = { "Something is near (%d)", "Hay algo cerca (%d)", "Tem algo perto (%d)" },
	["危ない……"] = { "Watch out……", "Cuidado……", "Cuidado……" },
	["危険"] = { "Danger", "Peligro", "Perigo" },
	["新しいルール"] = { "NEW RULE", "REGLA NUEVA", "NOVA REGRA" },
	["懐中電灯に電池ができた。"] = { "The flashlight now has a battery.", "La linterna ahora tiene batería.", "A lanterna agora tem bateria." },
	["点けていると %d 秒もつ。"] = { "It lasts %d seconds while on.", "Prendida dura %d segundos.", "Ligada, dura %d segundos." },
	["切れたら %d 秒間 光なし。"] = { "When it dies: %d seconds without light.", "Si se agota: %d segundos sin luz.", "Se acabar: %d segundos sem luz." },
	["消していると 自然に充電される。"] = { "It recharges while off.", "Apagada se recarga sola.", "Desligada, recarrega sozinha." },
	["電池切れ"] = { "EMPTY", "SIN BATERÍA", "SEM BATERIA" },
	["懐中電灯"] = { "Flashlight", "Linterna", "Lanterna" },
	["充電中"] = { "Charging", "Cargando", "Carregando" },
	["電池"] = { "Battery", "Batería", "Bateria" },
	["鍵を持っている：使って開ける"] = { "You have the key: open it", "Tenés la llave: abrir", "Você tem a chave: abrir" },
	["扉を開ける（鍵がかかっている）"] = { "Open the door (locked)", "Abrir la puerta (cerrada con llave)", "Abrir a porta (trancada)" },
	["隠れる"] = { "Hide", "Esconderse", "Esconder-se" },
	["隙間から出る"] = { "Get out", "Salir del hueco", "Sair do vão" },
	["動けない"] = { "You can't move", "No podés moverte", "Você não consegue se mexer" },
	["道を ふさがれている"] = { "The way is blocked", "Te bloquean el camino", "O caminho está bloqueado" },

	-- ── El maniquí del pasillo y el vendedor ──
	["……こんばんは :)"] = { "……Good evening :)", "……Buenas noches :)", "……Boa noite :)" },
	["迷っていますか？"] = { "Are you lost?", "¿Estás perdido?", "Está perdido?" },
	["助けが 必要ですか？"] = { "Do you need help?", "¿Necesitás ayuda?", "Precisa de ajuda?" },
	["はい"] = { "Yes", "Sí", "Sim" },
	["いいえ"] = { "No", "No", "Não" },
	["わかりました :)"] = { "Understood :)", "Entendido :)", "Entendi :)" },
	["どうぞ。 盾です。"] = { "Here. A shield.", "Tomá. Un escudo.", "Tome. Um escudo." },
	["一度だけ あなたを 守ってくれます。"] = { "It will protect you only once.", "Te va a proteger una sola vez.", "Vai te proteger só uma vez." },
	["では…… 幸運を :)"] = { "Well then…… good luck :)", "Bueno…… suerte :)", "Então…… boa sorte :)" },
	["そうですか。"] = { "I see.", "Ya veo.", "Entendo." },
	["幸運を 祈ります :)"] = { "I wish you luck :)", "Te deseo suerte :)", "Desejo boa sorte :)" },
	["ふふ…… ふふふ :)"] = { "Heh…… heh heh :)", "Je…… jejeje :)", "Hehe…… hehehe :)" },
	["もう 盾を 持っていますね。"] = { "You already have a shield.", "Ya tenés un escudo.", "Você já tem um escudo." },
	["……では、 もう一度。 幸運を :)"] = { "……Then, once more. Good luck :)", "……Entonces, otra vez. Suerte :)", "……Então, mais uma vez. Boa sorte :)" },
	["……いらっしゃいませ。"] = { "……Welcome.", "……Bienvenido.", "……Bem-vindo." },
	["ゆっくり 見ていってください :)"] = { "Take your time looking around :)", "Mirá tranquilo :)", "Fique à vontade para olhar :)" },
	["時間は たくさん ありますから。"] = { "There's plenty of time.", "Hay mucho tiempo.", "Tem bastante tempo." },
	["奥の扉の 鍵は ある？"] = { "Do you have the key to the back door?", "¿Tenés la llave de la puerta del fondo?", "Tem a chave da porta dos fundos?" },
	["なんでもない"] = { "Never mind", "Nada", "Nada" },
	["……おかえりなさい :)"] = { "……Welcome back :)", "……Bienvenido de vuelta :)", "……Bem-vindo de volta :)" },
	["そうですか :)"] = { "I see :)", "Ya veo :)", "Entendo :)" },
	["奥の扉……？"] = { "The back door……?", "¿La puerta del fondo……?", "A porta dos fundos……?" },
	["あそこには 何も ありませんよ。"] = { "There's nothing back there.", "Ahí no hay nada.", "Não tem nada lá." },
	["……"] = { "……", "……", "……" },
	["本当に 見たいのですか？"] = { "Do you really want to see?", "¿De verdad querés ver?", "Quer mesmo ver?" },
	["見たい"] = { "I want to see", "Quiero ver", "Quero ver" },
	["やめておく"] = { "Forget it", "Mejor no", "Melhor não" },
	["それがいい :)"] = { "That's for the best :)", "Es lo mejor :)", "É melhor assim :)" },
	["わかりました。"] = { "Understood.", "Entendido.", "Entendi." },
	["どうぞ。 従業員の鍵です。"] = { "Here. The staff key.", "Tomá. La llave de empleados.", "Tome. A chave dos funcionários." },
	["中のものには 触らないでくださいね。"] = { "Please don't touch anything inside.", "No toques nada de adentro, por favor.", "Não toque em nada lá dentro, por favor." },
	["みんな そう 言われたのに :)"] = { "Everyone was told the same :)", "A todos les dije lo mismo :)", "Todos ouviram o mesmo :)" },
	["……見ましたね :)"] = { "……You saw it :)", "……Lo viste :)", "……Você viu :)" },
	["大丈夫。"] = { "It's fine.", "Está bien.", "Tudo bem." },
	["まだ 決まっていません。"] = { "Nothing is decided yet.", "Todavía no está decidido.", "Ainda não está decidido." },
	["まだ 何か？ :)"] = { "Anything else? :)", "¿Algo más? :)", "Mais alguma coisa? :)" },
	["奥は 寒いでしょう :)"] = { "It's cold back there, isn't it :)", "Hace frío allá atrás, ¿no? :)", "Está frio lá atrás, né :)" },
	["あなたの顔、 いい顔ですね :)"] = { "You have a nice face :)", "Tenés una linda cara :)", "Você tem um rosto bonito :)" },
	["動いていませんよ。 ずっと ここに いました :)"] = {
		"I haven't moved. I've been here all along :)",
		"No me moví. Estuve acá todo el tiempo :)",
		"Eu não me mexi. Estive aqui o tempo todo :)",
	},
	["外は 長いでしょう。 ここに いれば いいのに :)"] = {
		"It's a long way out there. You could just stay :)",
		"Afuera es largo. Podrías quedarte acá :)",
		"Lá fora é longo. Você podia ficar aqui :)",
	},

	-- ── La trastienda ──
	["マネキンの頭が 箱いっぱい。"] = { "A box full of mannequin heads.", "Una caja llena de cabezas de maniquí.", "Uma caixa cheia de cabeças de manequim." },
	["どれも 同じ顔が 手で 描かれている :)"] = { "Each one has the same hand-drawn face :)", "Todas tienen la misma cara dibujada a mano :)", "Todas têm o mesmo rosto desenhado à mão :)" },
	["ひとつだけ、 泣き顔が 塗りつぶされている。"] = { "Only one has a crying face painted over.", "Solo una tiene una cara llorando tachada.", "Só uma tem um rosto chorando coberto de tinta." },
	["顔のない マネキン。"] = { "A faceless mannequin.", "Un maniquí sin cara.", "Um manequim sem rosto." },
	["首の札に 「次」 と 書いてある。"] = { "The tag on its neck says \"NEXT\".", "La etiqueta del cuello dice \"SIGUIENTE\".", "A etiqueta no pescoço diz \"PRÓXIMO\"." },
	["……背の高さが あなたと 同じだ。"] = { "……It's exactly your height.", "……Mide lo mismo que vos.", "……Tem a sua altura." },
	["タイムカードが 何十枚も。"] = { "Dozens of time cards.", "Decenas de tarjetas de fichar.", "Dezenas de cartões de ponto." },
	["名前は 全部 黒く 塗りつぶされている。"] = { "Every name is blacked out.", "Todos los nombres están tachados de negro.", "Todos os nomes estão riscados de preto." },
	["一番新しい 一枚だけ 名前がない。 打刻： 1000歩。"] = {
		"Only the newest one has no name. Clocked in: 1000 steps.",
		"Solo la más nueva no tiene nombre. Marcada: 1000 pasos.",
		"Só o mais novo não tem nome. Registro: 1000 passos.",
	},
	["電池の切れた 懐中電灯の山。"] = { "A pile of dead flashlights.", "Una pila de linternas sin batería.", "Uma pilha de lanternas sem bateria." },
	["片方だけの靴、 割れた眼鏡。"] = { "Single shoes, broken glasses.", "Zapatos sin su par, anteojos rotos.", "Sapatos sem par, óculos quebrados." },
	["前の 客たちの ものだろうか。"] = { "Did they belong to earlier customers?", "¿Serán de los clientes de antes?", "Seriam dos clientes de antes?" },
	["店員の規則"] = { "STAFF RULES", "REGLAS DEL PERSONAL", "REGRAS DOS FUNCIONÁRIOS" },
	["一、 客には いつも 笑顔で。"] = { "1. Always smile at customers.", "1. Siempre sonreír a los clientes.", "1. Sempre sorrir para os clientes." },
	["二、 客を 外に 出さないこと。"] = { "2. Never let customers leave.", "2. No dejar salir a los clientes.", "2. Nunca deixar os clientes saírem." },
	["三、 新しい顔が 決まるまで 待つこと :)"] = { "3. Wait until the new face is chosen :)", "3. Esperar hasta que se elija la cara nueva :)", "3. Esperar até o rosto novo ser escolhido :)" },
	["廊下の写真が 何十枚も 貼ってある。"] = { "Dozens of photos of the corridor are pinned up.", "Hay decenas de fotos del pasillo pegadas.", "Dezenas de fotos do corredor estão coladas." },
	["どの写真にも 奥に 小さな 人影。"] = { "Every photo has a small figure in the back.", "En cada foto hay una figurita al fondo.", "Toda foto tem uma pequena figura no fundo." },
	["一番新しい 一枚には…… あなたの 背中が 写っている。"] = {
		"The newest one…… shows your back.",
		"En la más nueva…… se ve tu espalda.",
		"Na mais nova…… aparecem as suas costas.",
	},

	-- ── Susurros de la tensión ──
	["見ているよ"] = { "I'm watching", "Te estoy mirando", "Estou olhando" },
	["うしろにいる"] = { "I'm behind you", "Estoy atrás tuyo", "Estou atrás de você" },
	["ふりむくな"] = { "Don't turn around", "No te des vuelta", "Não se vire" },
	["ずっとここにいた"] = { "I was always here", "Siempre estuve acá", "Sempre estive aqui" },
	["もうここにいる"] = { "I'm already here", "Ya estoy acá", "Já estou aqui" },
	["あるきつづけて"] = { "Keep walking", "Seguí caminando", "Continue andando" },
	["なぜもどってきた"] = { "Why did you come back", "Por qué volviste", "Por que você voltou" },
	["いれて"] = { "Let me in", "Dejame entrar", "Me deixa entrar" },
	["もうすぐそこ"] = { "Almost there", "Ya casi", "Quase aí" },
	["もうおそい"] = { "Too late", "Ya es tarde", "Tarde demais" },

	-- ── Pistas de las entidades nuevas ──
	["……照らして"] = { "……light her up", "……alumbrala", "……ilumine" },
	["……隠れて"] = { "……hide", "……escondete", "……esconda-se" },
	["……通り過ぎる前に照らして"] = { "……light it before you pass", "……alumbralo antes de pasar", "……ilumine antes de passar" },
	["……隠れて。明かりは消して"] = { "……hide. Lights off", "……escondete. Apagá la luz", "……esconda-se. Apague a luz" },
	["……声のする方を照らして"] = { "……light where the voice is", "……alumbrá hacia la voz", "……ilumine de onde vem a voz" },

	-- ── Pantalla de muerte ──
	["ずっといっしょにあそぼう"] = { "Let's play together forever", "Juguemos juntos para siempre", "Vamos brincar juntos para sempre" },
	["もうわたしのにんぎょう"] = { "You're my doll now", "Ahora sos mi muñeco", "Agora você é meu boneco" },
	["見てはいけなかった"] = { "You shouldn't have looked", "No tenías que mirar", "Você não devia ter olhado" },
	["今度は彼女があなたを見ている"] = { "Now she is watching you", "Ahora ella te mira a vos", "Agora ela está olhando para você" },
	["ずっと後ろにいた"] = { "It was behind you all along", "Estuvo atrás tuyo todo el tiempo", "Estava atrás de você o tempo todo" },
	["一度も目を離さなかった"] = { "It never took its eye off you", "Nunca te sacó el ojo de encima", "Nunca tirou o olho de você" },
	["隠れる場所はなかった"] = { "There was nowhere to hide", "No había dónde esconderse", "Não havia onde se esconder" },
	["息の音が聞こえた"] = { "It heard you breathing", "Escuchó tu respiración", "Ouviu a sua respiração" },
	["照らすべきだった"] = { "You should have used the light", "Tenías que alumbrarlo", "Você devia ter iluminado" },
	["光は遅すぎた"] = { "The light came too late", "La luz llegó tarde", "A luz chegou tarde demais" },
	["ヴェールの下を見てしまった"] = { "You saw under the veil", "Viste debajo del velo", "Você viu debaixo do véu" },
	["花嫁はあなたを選んだ"] = { "The bride chose you", "La novia te eligió", "A noiva escolheu você" },
	["上を見るべきだった"] = { "You should have looked up", "Tenías que mirar arriba", "Você devia ter olhado para cima" },
	["縄はまだ揺れている"] = { "The rope is still swinging", "La soga todavía se mece", "A corda ainda balança" },
	["笑い声は穴の中から"] = { "The laughter came from the hole", "La risa venía del hueco", "A risada vinha do buraco" },
	["照らさずに通り過ぎた"] = { "You walked past without light", "Pasaste sin alumbrar", "Você passou sem iluminar" },
	["光が見えた"] = { "It saw your light", "Vio tu luz", "Viu a sua luz" },
	["息を止めるべきだった"] = { "You should have held your breath", "Tenías que aguantar la respiración", "Você devia ter prendido a respiração" },
	["暗闇に食べられた"] = { "The darkness ate you", "La oscuridad te devoró", "A escuridão te devorou" },
	["目をそらした"] = { "You looked away", "Miraste para otro lado", "Você desviou o olhar" },
	["誰も探しに来ない。"] = { "No one is coming to look for you.", "Nadie va a venir a buscarte.", "Ninguém virá te procurar." },
	["廊下はもうあなたを忘れた。"] = { "The corridor has already forgotten you.", "El pasillo ya te olvidó.", "O corredor já te esqueceu." },
	["あなたの居場所はここだ。"] = { "This is where you belong.", "Tu lugar es este.", "Seu lugar é aqui." },
	["もう出られない。"] = { "You can't get out anymore.", "Ya no podés salir.", "Você não pode mais sair." },

	-- ── Objetos ──
	["地図"] = { "Map", "Mapa", "Mapa" },
	["盾"] = { "Shield", "Escudo", "Escudo" },
	["鍵"] = { "Key", "Llave", "Chave" },
	["最新の地図"] = { "Updated map", "Mapa actualizado", "Mapa atualizado" },
	["従業員の鍵"] = { "Staff key", "Llave de empleados", "Chave dos funcionários" },
	["Fで点ける"] = { "F to turn on", "F para prender", "F para ligar" },
	["Mで見る"] = { "M to view", "M para ver", "M para ver" },
	["一度だけ 致命的な攻撃を防ぐ"] = { "Blocks one deadly attack", "Frena un ataque mortal una vez", "Bloqueia um ataque mortal uma vez" },
	["1000歩目の扉を開ける"] = { "Opens the door at step 1000", "Abre la puerta del paso 1000", "Abre a porta do passo 1000" },
	["Mで見る：存在を赤く示す"] = { "M to view: shows presences in red", "M para ver: marca presencias en rojo", "M para ver: mostra presenças em vermelho" },
	["関係者以外立入禁止の扉"] = { "The staff-only door", "La puerta solo para personal", "A porta só para funcionários" },

	-- ── Ventanas de compra (cada 500 pasos) ──
	["エラー %d"] = { "Error %d", "Error %d", "Erro %d" },
	["廊下があなたの硬貨を検出した。"] = {
		"The corridor detected coins in your pocket.",
		"El pasillo detectó monedas en tu bolsillo.",
		"O corredor detectou moedas no seu bolso.",
	},
	["何か買いますか？　所持：%d 枚"] = {
		"Buy something? You have %d coins.",
		"¿Querés comprar algo? Tenés %d monedas.",
		"Quer comprar algo? Você tem %d moedas.",
	},
	["%s（%d 枚）"] = { "%s (%d coins)", "%s (%d monedas)", "%s (%d moedas)" },
	["歩数 x%d・1分"] = { "Steps x%d · 1 min", "Pasos x%d · 1 min", "Passos x%d · 1 min" },
	["歩数 x3"] = { "Steps x3", "Pasos x3", "Passos x3" },
	["歩数 x4"] = { "Steps x4", "Pasos x4", "Passos x4" },
	["歩数 x5"] = { "Steps x5", "Pasos x5", "Passos x5" },
	["店を出ると始まる"] = { "starts when you leave the shop", "empieza al salir de la tienda", "começa ao sair da loja" },
	["休憩所に入る"] = { "Enter the shop (rest stop)", "Entrar a la tienda (descanso)", "Entrar na loja (descanso)" },
	["また来ましたね :)"] = { "You came back :)", "Volviste :)", "Você voltou :)" },
	["キャンセル"] = { "Cancel", "Cancelar", "Cancelar" },
	["硬貨が足りない。"] = { "Not enough coins.", "No te alcanzan las monedas.", "Moedas insuficientes." },
	["購入できなかった。"] = { "Couldn't buy it.", "No se pudo comprar.", "Não foi possível comprar." },
	["歩数 x%d！"] = { "Steps x%d!", "¡Pasos x%d!", "Passos x%d!" },
	["ブースト終了"] = { "Boost over", "Se terminó el boost", "O boost acabou" },

	-- ── Menú ──
	["プレイ"] = { "play", "jugar", "jogar" },
	["オプション"] = { "options", "opciones", "opções" },
	["ランキング"] = { "rankings", "rankings", "rankings" },
	["寄付"] = { "donations", "donaciones", "doações" },
	["戻る"] = { "back", "volver", "voltar" },
	["言語"] = { "language", "idioma", "idioma" },
	["世界トップ"] = { "world top", "top mundial", "top mundial" },
	["週間トップ"] = { "this week", "top semanal", "top semanal" },
	["あなたの歩数"] = { "your steps", "tus pasos", "seus passos" },
	["寄付トップ"] = { "top donors", "top donadores", "top doadores" },
	["トップ %d"] = { "top %d", "top %d", "top %d" },
	["最高記録"] = { "your best", "tu récord", "seu recorde" },
	["今週の最高"] = { "best this week", "mejor de la semana", "melhor da semana" },
	["世界順位"] = { "world rank", "puesto mundial", "posição mundial" },
	["読み込み中……"] = { "loading……", "cargando……", "carregando……" },
	["まだ記録がない"] = { "no records yet", "todavía no hay récords", "ainda não há recordes" },
	["ゲームが公開されると使えます"] = {
		"available once the game is published",
		"funciona cuando el juego esté publicado",
		"funciona quando o jogo estiver publicado",
	},
	["接続できなかった。後で試して"] = {
		"couldn't connect. try again later",
		"no se pudo conectar. probá más tarde",
		"não foi possível conectar. tente mais tarde",
	},
	["ゲームを応援する"] = {
		"if you want to help keep the corridor open",
		"si querés ayudar a que el pasillo siga abierto",
		"se quiser ajudar a manter o corredor aberto",
	},
	["寄付は任意です。ゲームはずっと無料です"] = {
		"donating is optional. the game is and will stay free.",
		"donar es opcional. el juego es y va a seguir siendo gratis.",
		"doar é opcional. o jogo é e vai continuar grátis.",
	},
	["ありがとう！"] = { "thank you.", "gracias.", "obrigado." },
	["毎週月曜日にリセット"] = { "resets every monday", "se reinicia cada lunes", "reinicia toda segunda-feira" },
	["廊下は まだ 続いている"] = { "the corridor keeps going", "el pasillo sigue", "o corredor continua" },
	["W S  選ぶ    Enter  決定"] = { "w s  choose    enter  select", "w s  elegir    enter  aceptar", "w s  escolher    enter  confirmar" },
	["最高  %d 歩"] = { "best  %d steps", "récord  %d pasos", "recorde  %d passos" },
}

local COL = { en = 1, es = 2, pt = 3 }

function Lang.has(s: string): boolean
	return S[s] ~= nil
end

-- Traduce una frase (y, si tiene %d o %s, la completa con los valores)
function Lang.t(s: string, ...): string
	local out = s
	local row = S[s]
	local col = COL[Lang.current]
	if row and col then
		out = row[col]
	end
	if select("#", ...) > 0 then
		return string.format(out, ...)
	end
	return out
end

function Lang.set(code: string)
	if not Lang.NAMES[code] or code == Lang.current then
		return
	end
	Lang.current = code
	for _, f in listeners do
		task.spawn(f, code)
	end
end

function Lang.onChange(f)
	table.insert(listeners, f)
end

return Lang
