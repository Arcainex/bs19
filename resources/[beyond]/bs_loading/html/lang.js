// Loading-screen catalogs. Saved account language, or the server default, arrives with the connection handover.
const LANGS = {
en: {
  "day": "DAY",
  "since": "SINCE THE OUTBREAK",
  "note": "FIELD NOTE",
  "uplink": "ESTABLISHING UPLINK",
  "init": "initialising {x}",
  "systems": "systems",
  "reading": "reading {n} data files",
  "mounting": "mounting {x}",
  "archive": "archive",
  "rebuild": "rebuilding the world",
  "loading": "loading {x}",
  "welcome": "welcome to what is left",
  "log": [
    "Relay is live. If anyone is receiving this, you are not the last.",
    "Blaine County shelter is past capacity. They are turning people away at the fence.",
    "Do not follow the highway south. Whatever came through it is still there.",
    "Water at the reservoir tested clean. Boil it anyway.",
    "We lost the eastern checkpoint overnight. No survivors accounted for.",
    "They move slow until they hear you. Then they do not.",
    "Trading post at the camp is still standing. Bring something worth having.",
    "Four of us left from a group of twenty. We keep going anyway."
  ],
  "notes": [
    "Sound carries further than you think. A gunshot brings the whole street.",
    "A crowded room is a dead end. Always know where the second door is.",
    "Bandages before bullets. You cannot shoot what you cannot stand up for.",
    "Scrap is worth more than money. Money stopped meaning anything years ago.",
    "Night doubles their numbers. Whatever you need, get it before dark.",
    "Nobody survives alone out here. Not for long.",
    "Check the bodies. Check them again. People hide things.",
    "If it is quiet, something already cleared the area. Ask yourself what."
  ]
},
pt: { day: 'DIA', since: 'DESDE O SURTO', note: 'NOTA DE CAMPO', uplink: 'A ESTABELECER LIGAÇÃO',
  init: 'a iniciar {x}', systems: 'sistemas', reading: 'a ler {n} ficheiros de dados', mounting: 'a montar {x}', archive: 'arquivo',
  rebuild: 'a reconstruir o mundo', loading: 'a carregar {x}', welcome: 'bem-vindo ao que resta',
  log: ['Relé ativo. Se alguém estiver a receber isto, não és o último.','O abrigo de Blaine County está acima da capacidade. Estão a recusar pessoas na vedação.','Não sigas a autoestrada para sul. O que passou por ela ainda lá está.','A água do reservatório deu limpa. Ferve-a na mesma.','Perdemos o posto de controlo leste esta noite. Nenhum sobrevivente.','São lentos até te ouvirem. Depois deixam de ser.','O posto de troca no acampamento ainda está de pé. Traz algo que valha a pena.','Restamos quatro de um grupo de vinte. Continuamos na mesma.'],
  notes: ['O som vai mais longe do que pensas. Um tiro traz a rua inteira.','Uma sala cheia é um beco sem saída. Sabe sempre onde fica a segunda porta.','Ligaduras antes de balas. Não disparas se não te aguentas de pé.','Sucata vale mais que dinheiro. O dinheiro deixou de valer há anos.','A noite duplica-os. O que precisares, arranja antes de escurecer.','Ninguém sobrevive sozinho aqui. Não por muito tempo.','Revista os corpos. Revista outra vez. As pessoas escondem coisas.','Se está silencioso, algo já limpou a zona. Pergunta-te o quê.'] },
de: { day: 'TAG', since: 'SEIT DEM AUSBRUCH', note: 'FELDNOTIZ', uplink: 'VERBINDUNG WIRD AUFGEBAUT',
  init: 'initialisiere {x}', systems: 'Systeme', reading: 'lese {n} Datendateien', mounting: 'binde {x} ein', archive: 'Archiv',
  rebuild: 'die Welt wird neu aufgebaut', loading: 'lade {x}', welcome: 'willkommen in dem, was übrig ist',
  log: ['Das Relais ist aktiv. Wenn das jemand empfängt: Du bist nicht der Letzte.','Der Schutzraum in Blaine County ist überfüllt. Am Zaun werden Leute abgewiesen.','Folgt nicht dem Highway nach Süden. Was da durchkam, ist immer noch dort.','Das Wasser am Stausee ist sauber getestet. Trotzdem abkochen.','Wir haben den Ostposten über Nacht verloren. Keine Überlebenden.','Sie sind langsam, bis sie dich hören. Dann nicht mehr.','Der Handelsposten im Lager steht noch. Bringt etwas Wertvolles mit.','Vier von zwanzig sind übrig. Wir machen trotzdem weiter.'],
  notes: ['Geräusche tragen weiter, als du denkst. Ein Schuss lockt die ganze Straße an.','Ein voller Raum ist eine Sackgasse. Kenne immer die zweite Tür.','Verbände vor Kugeln. Wer nicht stehen kann, kann nicht schießen.','Schrott ist mehr wert als Geld. Geld bedeutet seit Jahren nichts mehr.','Nachts sind es doppelt so viele. Besorg alles vor der Dunkelheit.','Allein überlebt hier niemand. Nicht lange.','Durchsuch die Leichen. Und dann nochmal. Leute verstecken Dinge.','Wenn es still ist, hat schon etwas aufgeräumt. Frag dich, was.'] },
pl: { day: 'DZIEŃ', since: 'OD WYBUCHU EPIDEMII', note: 'NOTATKA', uplink: 'NAWIĄZYWANIE ŁĄCZNOŚCI',
  init: 'inicjalizacja: {x}', systems: 'systemy', reading: 'odczyt {n} plików danych', mounting: 'montowanie: {x}', archive: 'archiwum',
  rebuild: 'odbudowa świata', loading: 'wczytywanie: {x}', welcome: 'witaj w tym, co zostało',
  log: ['Przekaźnik działa. Jeśli ktoś to odbiera, nie jesteś ostatni.','Schron w Blaine County jest przepełniony. Odsyłają ludzi spod ogrodzenia.','Nie jedźcie autostradą na południe. To, co nią przeszło, wciąż tam jest.','Woda ze zbiornika jest czysta. I tak ją przegotuj.','Straciliśmy w nocy wschodni posterunek. Brak ocalałych.','Są powolni, dopóki cię nie usłyszą. Potem już nie.','Punkt handlowy w obozie wciąż stoi. Przynieś coś wartościowego.','Z dwudziestu zostało nas czworo. I tak idziemy dalej.'],
  notes: ['Dźwięk niesie się dalej, niż myślisz. Strzał ściąga całą ulicę.','Zatłoczony pokój to ślepy zaułek. Zawsze znaj drugie wyjście.','Bandaże przed nabojami. Nie strzelisz, jeśli nie ustoisz.','Złom jest wart więcej niż pieniądze. Pieniądze dawno straciły sens.','Nocą jest ich dwa razy więcej. Załatw wszystko przed zmrokiem.','Nikt tu nie przetrwa sam. Nie na długo.','Przeszukaj ciała. Potem jeszcze raz. Ludzie chowają rzeczy.','Jeśli jest cicho, coś już oczyściło teren. Zastanów się, co.'] },
tr: { day: 'GÜN', since: 'SALGINDAN BU YANA', note: 'SAHA NOTU', uplink: 'BAĞLANTI KURULUYOR',
  init: '{x} başlatılıyor', systems: 'sistemler', reading: '{n} veri dosyası okunuyor', mounting: '{x} bağlanıyor', archive: 'arşiv',
  rebuild: 'dünya yeniden kuruluyor', loading: '{x} yükleniyor', welcome: 'geriye kalana hoş geldin',
  log: ['Röle çalışıyor. Bunu alan biri varsa, son kişi sen değilsin.','Blaine County sığınağı kapasitesini aştı. Çitte insanları geri çeviriyorlar.','Otoyoldan güneye gitmeyin. Oradan geçen şey hâlâ orada.','Barajdaki su temiz çıktı. Yine de kaynatın.','Doğu kontrol noktasını gece kaybettik. Hayatta kalan yok.','Seni duyana kadar yavaşlar. Sonra değil.','Kamptaki takas noktası hâlâ ayakta. Değerli bir şey getirin.','Yirmi kişilik gruptan dört kişi kaldık. Yine de devam ediyoruz.'],
  notes: ['Ses sandığından uzağa gider. Bir silah sesi bütün sokağı getirir.','Kalabalık bir oda çıkmaz sokaktır. İkinci kapının yerini hep bil.','Önce sargı, sonra mermi. Ayakta duramazsan ateş edemezsin.','Hurda paradan değerli. Para yıllar önce anlamını yitirdi.','Gece sayıları ikiye katlanır. Ne lazımsa hava kararmadan al.','Burada kimse tek başına hayatta kalmaz. Uzun süre değil.','Cesetleri ara. Sonra bir daha ara. İnsanlar bir şeyler saklar.','Ortalık sessizse, bir şey bölgeyi çoktan temizlemiştir. Ne olduğunu düşün.'] },
es: { day: 'DÍA', since: 'DESDE EL BROTE', note: 'NOTA DE CAMPO', uplink: 'ESTABLECIENDO ENLACE',
  init: 'iniciando {x}', systems: 'sistemas', reading: 'leyendo {n} archivos de datos', mounting: 'montando {x}', archive: 'archivo',
  rebuild: 'reconstruyendo el mundo', loading: 'cargando {x}', welcome: 'bienvenido a lo que queda',
  log: ['El repetidor está activo. Si alguien recibe esto, no eres el último.','El refugio de Blaine County está lleno. Están rechazando gente en la valla.','No sigáis la autopista hacia el sur. Lo que pasó por ahí sigue allí.','El agua del embalse ha dado limpia. Hiérvela igualmente.','Perdimos el control este esta noche. No hay supervivientes.','Son lentos hasta que te oyen. Luego ya no.','El puesto de comercio del campamento sigue en pie. Trae algo que valga la pena.','Quedamos cuatro de un grupo de veinte. Seguimos igualmente.'],
  notes: ['El sonido llega más lejos de lo que crees. Un disparo atrae a toda la calle.','Una sala llena es un callejón sin salida. Conoce siempre la segunda puerta.','Vendas antes que balas. No puedes disparar si no te tienes en pie.','La chatarra vale más que el dinero. El dinero dejó de importar hace años.','De noche son el doble. Lo que necesites, consíguelo antes de que oscurezca.','Aquí nadie sobrevive solo. No por mucho tiempo.','Registra los cuerpos. Y otra vez. La gente esconde cosas.','Si hay silencio, algo ya limpió la zona. Pregúntate qué.'] },
fr: { day: 'JOUR', since: "DEPUIS L'ÉPIDÉMIE", note: 'NOTE DE TERRAIN', uplink: 'CONNEXION EN COURS',
  init: 'initialisation : {x}', systems: 'systèmes', reading: 'lecture de {n} fichiers de données', mounting: 'montage : {x}', archive: 'archive',
  rebuild: 'reconstruction du monde', loading: 'chargement : {x}', welcome: 'bienvenue dans ce qui reste',
  log: ["Le relais est actif. Si quelqu'un reçoit ceci, tu n'es pas le dernier.","L'abri de Blaine County est plein. Ils refoulent les gens à la clôture.","Ne suivez pas l'autoroute vers le sud. Ce qui l'a traversée y est toujours.","L'eau du réservoir est propre. Faites-la bouillir quand même.","Nous avons perdu le poste est cette nuit. Aucun survivant.","Ils sont lents jusqu'à ce qu'ils t'entendent. Après, non.","Le comptoir du camp tient toujours. Apportez quelque chose qui vaut le coup.","Nous sommes quatre sur un groupe de vingt. On continue quand même."],
  notes: ["Le son porte plus loin que tu ne crois. Un coup de feu attire toute la rue.","Une pièce bondée est une impasse. Sache toujours où est la deuxième porte.","Les bandages avant les balles. On ne tire pas quand on ne tient pas debout.","La ferraille vaut plus que l'argent. L'argent ne veut plus rien dire depuis des années.","La nuit, ils sont deux fois plus nombreux. Trouve ce qu'il te faut avant le noir.","Personne ne survit seul ici. Pas longtemps.","Fouille les corps. Puis encore. Les gens cachent des choses.","Si c'est calme, quelque chose a déjà nettoyé la zone. Demande-toi quoi."] },
it: { day: 'GIORNO', since: "DALL'EPIDEMIA", note: 'NOTA DAL CAMPO', uplink: 'CONNESSIONE IN CORSO',
  init: 'avvio {x}', systems: 'sistemi', reading: 'lettura di {n} file di dati', mounting: 'montaggio {x}', archive: 'archivio',
  rebuild: 'ricostruzione del mondo', loading: 'caricamento {x}', welcome: 'benvenuto in ciò che resta',
  log: ["Il ripetitore è attivo. Se qualcuno riceve questo, non sei l'ultimo.","Il rifugio di Blaine County è pieno. Respingono la gente alla recinzione.","Non seguite l'autostrada verso sud. Quello che ci è passato è ancora lì.","L'acqua del bacino è risultata pulita. Bollitela comunque.","Stanotte abbiamo perso il posto di blocco est. Nessun sopravvissuto.","Sono lenti finché non ti sentono. Poi no.","Il posto di scambio al campo è ancora in piedi. Portate qualcosa che valga.","Siamo rimasti in quattro su venti. Andiamo avanti comunque."],
  notes: ['Il suono arriva più lontano di quanto pensi. Uno sparo richiama tutta la strada.','Una stanza affollata è un vicolo cieco. Sappi sempre dov\'è la seconda porta.','Bende prima dei proiettili. Non spari se non stai in piedi.','I rottami valgono più del denaro. Il denaro non conta più da anni.','Di notte sono il doppio. Quello che ti serve, prendilo prima del buio.','Qui nessuno sopravvive da solo. Non a lungo.','Perquisisci i corpi. Poi di nuovo. La gente nasconde le cose.','Se è tutto tranquillo, qualcosa ha già ripulito la zona. Chiediti cosa.'] },
ru: { day: 'ДЕНЬ', since: 'С НАЧАЛА ЭПИДЕМИИ', note: 'ПОЛЕВАЯ ЗАМЕТКА', uplink: 'УСТАНОВКА СВЯЗИ',
  init: 'инициализация: {x}', systems: 'системы', reading: 'чтение файлов данных: {n}', mounting: 'подключение: {x}', archive: 'архив',
  rebuild: 'мир восстанавливается', loading: 'загрузка: {x}', welcome: 'добро пожаловать в то, что осталось',
  log: ['Ретранслятор работает. Если кто-то это слышит, ты не последний.','Убежище в Блейн Каунти переполнено. У забора людей разворачивают.','Не идите по шоссе на юг. То, что прошло по нему, всё ещё там.','Вода в водохранилище чистая. Всё равно кипятите.','Ночью мы потеряли восточный пост. Выживших нет.','Они медленные, пока тебя не услышат. Потом нет.','Торговая точка в лагере ещё стоит. Приносите что-то ценное.','Из двадцати нас осталось четверо. Мы всё равно идём дальше.'],
  notes: ['Звук разносится дальше, чем кажется. Один выстрел собирает всю улицу.','Людная комната - тупик. Всегда знай, где вторая дверь.','Бинты важнее патронов. Не выстрелишь, если не стоишь на ногах.','Хлам ценнее денег. Деньги давно ничего не значат.','Ночью их вдвое больше. Всё нужное добудь до темноты.','В одиночку здесь никто не выживает. Не долго.','Обыщи тела. Потом ещё раз. Люди прячут вещи.','Если тихо, что-то уже зачистило район. Подумай, что именно.'] },
};
let LANG_CODE = 'en';
let LANG = LANGS.en;
function selectLoadingLanguage() {
  const data = window.nuiHandoverData;
  const code = data && data.bsLoading && data.bsLoading.language;
  LANG_CODE = typeof code === 'string' && Object.prototype.hasOwnProperty.call(LANGS, code) ? code : 'en';
  LANG = LANGS[LANG_CODE];
  document.documentElement.lang = LANG_CODE;
  return LANG_CODE;
}
function LT(key, vars, fallback) {
  const candidate = LANG[key];
  const text = typeof candidate === 'string' && candidate.length ? candidate : (LANGS.en[key] || fallback || key);
  return String(text).replace(/\{([\w_]+)\}/g, (match, name) =>
    vars && Object.prototype.hasOwnProperty.call(vars, name) ? String(vars[name]) : match);
}
function loadingTexts(key) {
  const base = LANGS.en[key] || [];
  const translated = Array.isArray(LANG[key]) ? LANG[key] : [];
  return base.map((text, index) => typeof translated[index] === 'string' && translated[index].length ? translated[index] : text);
}
