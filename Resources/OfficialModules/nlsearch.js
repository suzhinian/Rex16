/**
 * AI 自然语言影视搜索模块
 *
 * 用户输入自然语言描述（如「去年的高分科幻片」「类似盗梦空间的悬疑电影」「诺兰执导的作品」），
 * 通过后端 API 调用 LLM 解析意图 + TMDB 搜索，返回匹配结果。
 *
 * 后端通过 userId 进行限流和 Pro 用户识别。
 */

const API_BASE = "https://api.rexnow.tv/api/discovery/ai-search";

WidgetMetadata = {
  id: "rex.nlsearch",
  title: "AI 搜索",
  version: "1.0.1",
  requiredVersion: "0.0.1",
  description: "Rex AI 搜索模块，可用自然语言查找电影、剧集与相关作品",
  author: "Rex",
  site: "https://rexnow.tv",
  iconurl: "https://assets.rexnow.tv/scripts/rex-icon.png",
  // Rex generated i18n: begin
  i18n: {
    "en": {
      "AI 搜索": "AI Search",
      "Rex AI 搜索模块，可用自然语言查找电影、剧集与相关作品": "Rex AI search module for finding movies, series, and related titles with natural language",
      "AI 发现": "AI Discovery",
      "描述你想看的内容": "Describe What You Want to Watch",
      "用自然语言描述，AI 帮你找片": "Describe it naturally and AI will find titles for you",
      "随便推荐一点": "Recommend Something",
      "去年高分科幻片": "Top-rated sci-fi movies from last year",
      "诺兰的电影": "Movies by Christopher Nolan",
      "类似盗梦空间": "Movies like Inception",
      "语言": "Language",
      "用户 ID": "User ID",
      "搜索关键词": "Search Query",
      "最近热门美剧": "Popular recent US series"
    },
    "zh-Hant": {
      "AI 搜索": "AI 搜尋",
      "Rex AI 搜索模块，可用自然语言查找电影、剧集与相关作品": "Rex AI 搜尋模組，可用自然語言尋找電影、劇集與相關作品",
      "AI 发现": "AI 探索",
      "描述你想看的内容": "描述你想看的內容",
      "用自然语言描述，AI 帮你找片": "用自然語言描述，AI 幫你找片",
      "随便推荐一点": "隨便推薦一點",
      "去年高分科幻片": "去年高分科幻片",
      "诺兰的电影": "諾蘭的電影",
      "类似盗梦空间": "類似《潛行凶間》",
      "语言": "語言",
      "用户 ID": "使用者 ID",
      "搜索关键词": "搜尋關鍵字",
      "最近热门美剧": "最近熱門美劇"
    },
    "ja": {
      "AI 搜索": "AI検索",
      "Rex AI 搜索模块，可用自然语言查找电影、剧集与相关作品": "自然言語で映画、ドラマ、関連作品を探せるRex AI検索モジュール",
      "AI 发现": "AIで探す",
      "描述你想看的内容": "見たい作品を説明",
      "用自然语言描述，AI 帮你找片": "自然な言葉で説明するとAIが作品を探します",
      "随便推荐一点": "何かおすすめ",
      "去年高分科幻片": "昨年の高評価SF映画",
      "诺兰的电影": "クリストファー・ノーランの映画",
      "类似盗梦空间": "『インセプション』に似た作品",
      "语言": "言語",
      "用户 ID": "ユーザーID",
      "搜索关键词": "検索キーワード",
      "最近热门美剧": "最近人気のアメリカドラマ"
    },
    "ko": {
      "AI 搜索": "AI 검색",
      "Rex AI 搜索模块，可用自然语言查找电影、剧集与相关作品": "자연어로 영화, 시리즈 및 관련 작품을 찾는 Rex AI 검색 모듈",
      "AI 发现": "AI 발견",
      "描述你想看的内容": "보고 싶은 콘텐츠 설명",
      "用自然语言描述，AI 帮你找片": "자연어로 설명하면 AI가 작품을 찾아줍니다",
      "随便推荐一点": "아무거나 추천",
      "去年高分科幻片": "작년 평점 높은 SF 영화",
      "诺兰的电影": "크리스토퍼 놀란 영화",
      "类似盗梦空间": "인셉션과 비슷한 작품",
      "语言": "언어",
      "用户 ID": "사용자 ID",
      "搜索关键词": "검색어",
      "最近热门美剧": "최근 인기 미국 드라마"
    },
    "es": {
      "AI 搜索": "Búsqueda con IA",
      "Rex AI 搜索模块，可用自然语言查找电影、剧集与相关作品": "Módulo de búsqueda con IA de Rex para encontrar películas, series y títulos relacionados usando lenguaje natural",
      "AI 发现": "Descubrir con IA",
      "描述你想看的内容": "Describe qué quieres ver",
      "用自然语言描述，AI 帮你找片": "Descríbelo de forma natural y la IA encontrará títulos",
      "随便推荐一点": "Recomiéndame algo",
      "去年高分科幻片": "Películas de ciencia ficción mejor valoradas del año pasado",
      "诺兰的电影": "Películas de Christopher Nolan",
      "类似盗梦空间": "Películas como Origen",
      "语言": "Idioma",
      "用户 ID": "ID de usuario",
      "搜索关键词": "Consulta de búsqueda",
      "最近热门美剧": "Series estadounidenses populares recientes"
    },
    "fr": {
      "AI 搜索": "Recherche IA",
      "Rex AI 搜索模块，可用自然语言查找电影、剧集与相关作品": "Module de recherche IA Rex pour trouver films, séries et œuvres associées en langage naturel",
      "AI 发现": "Découverte IA",
      "描述你想看的内容": "Décrivez ce que vous voulez voir",
      "用自然语言描述，AI 帮你找片": "Décrivez-le naturellement et l'IA trouvera des titres",
      "随便推荐一点": "Recommandez-moi quelque chose",
      "去年高分科幻片": "Films de science-fiction bien notés de l'année dernière",
      "诺兰的电影": "Films de Christopher Nolan",
      "类似盗梦空间": "Films similaires à Inception",
      "语言": "Langue",
      "用户 ID": "Identifiant utilisateur",
      "搜索关键词": "Requête de recherche",
      "最近热门美剧": "Séries américaines récentes et populaires"
    },
    "pt-BR": {
      "AI 搜索": "Busca com IA",
      "Rex AI 搜索模块，可用自然语言查找电影、剧集与相关作品": "Módulo de busca com IA do Rex para encontrar filmes, séries e títulos relacionados em linguagem natural",
      "AI 发现": "Descoberta com IA",
      "描述你想看的内容": "Descreva o que você quer assistir",
      "用自然语言描述，AI 帮你找片": "Descreva naturalmente e a IA encontrará títulos",
      "随便推荐一点": "Recomende algo",
      "去年高分科幻片": "Filmes de ficção científica mais bem avaliados do ano passado",
      "诺兰的电影": "Filmes de Christopher Nolan",
      "类似盗梦空间": "Filmes como A Origem",
      "语言": "Idioma",
      "用户 ID": "ID do usuário",
      "搜索关键词": "Termo de busca",
      "最近热门美剧": "Séries americanas populares recentes"
    },
    "ru": {
      "AI 搜索": "Поиск с ИИ",
      "Rex AI 搜索模块，可用自然语言查找电影、剧集与相关作品": "Модуль поиска Rex с ИИ для поиска фильмов, сериалов и похожих произведений на естественном языке",
      "AI 发现": "ИИ-рекомендации",
      "描述你想看的内容": "Опишите, что хотите посмотреть",
      "用自然语言描述，AI 帮你找片": "Опишите своими словами, и ИИ найдёт подходящие варианты",
      "随便推荐一点": "Посоветуйте что-нибудь",
      "去年高分科幻片": "Лучшие фантастические фильмы прошлого года",
      "诺兰的电影": "Фильмы Кристофера Нолана",
      "类似盗梦空间": "Фильмы, похожие на «Начало»",
      "语言": "Язык",
      "用户 ID": "ID пользователя",
      "搜索关键词": "Поисковый запрос",
      "最近热门美剧": "Популярные новые сериалы США"
    },
    "ar": {
      "AI 搜索": "بحث بالذكاء الاصطناعي",
      "Rex AI 搜索模块，可用自然语言查找电影、剧集与相关作品": "وحدة بحث Rex بالذكاء الاصطناعي للعثور على الأفلام والمسلسلات والأعمال المشابهة باللغة الطبيعية",
      "AI 发现": "اكتشاف بالذكاء الاصطناعي",
      "描述你想看的内容": "صِف ما تريد مشاهدته",
      "用自然语言描述，AI 帮你找片": "صِف طلبك بشكل طبيعي وسيبحث الذكاء الاصطناعي عن أعمال مناسبة",
      "随便推荐一点": "اقترح شيئاً",
      "去年高分科幻片": "أفلام خيال علمي عالية التقييم من العام الماضي",
      "诺兰的电影": "أفلام كريستوفر نولان",
      "类似盗梦空间": "أفلام مثل Inception",
      "语言": "اللغة",
      "用户 ID": "معرّف المستخدم",
      "搜索关键词": "عبارة البحث",
      "最近热门美剧": "مسلسلات أمريكية حديثة ورائجة"
    }
  },
  // Rex generated i18n: end
  modules: [
    {
      id: "aiDiscover",
      title: "AI 发现",
      functionName: "nlSearch",
      cacheDuration: 3600,
      params: [
        {
          name: "keyword",
          title: "描述你想看的内容",
          type: "input",
          value: "随便推荐一点",
          description: "用自然语言描述，AI 帮你找片",
          placeholders: [
            { title: "随便推荐一点", value: "随便推荐一点" },
            { title: "去年高分科幻片", value: "去年高分科幻片" },
            { title: "诺兰的电影", value: "诺兰的电影" },
            { title: "类似盗梦空间", value: "类似盗梦空间" },
          ],
        },
        {
          name: "language",
          title: "语言",
          type: "language",
          value: "zh-CN",
        },
        {
          name: "userId",
          title: "用户 ID",
          type: "userId",
        },
      ],
    },
  ],
  search: {
    title: "AI 搜索",
    functionName: "nlSearch",
    params: [
      {
        name: "keyword",
        title: "搜索关键词",
        type: "input",
        description: "用自然语言描述，AI 帮你找片",
        placeholders: [
          { title: "去年高分科幻片", value: "去年高分科幻片" },
          { title: "诺兰的电影", value: "诺兰的电影" },
          { title: "类似盗梦空间", value: "类似盗梦空间" },
          { title: "最近热门美剧", value: "最近热门美剧" },
        ],
      },
      {
        name: "language",
        title: "语言",
        type: "language",
        value: "zh-CN",
      },
      {
        name: "userId",
        title: "用户 ID",
        type: "userId",
      },
    ],
  },
};

async function nlSearch(params = {}) {
  const keyword = (params.keyword || params.query || "").trim();
  if (!keyword) throw new Error("请输入搜索描述");

  const language = params.language || "zh-CN";

  try {
    const response = await Widget.http.post(
      `${API_BASE}/search`,
      { query: keyword, userId: params.userId || "", language: language },
      { headers: { "Content-Type": "application/json" } }
    );

    const data = response.data;

    if (!data || !data.success) {
      throw new Error((data && data.message) || "搜索失败");
    }

    return data.data || [];
  } catch (error) {
    console.error("[AI搜索] 请求失败:", error.message || error);
    throw new Error("AI 搜索服务暂时不可用，请稍后再试");
  }
}
