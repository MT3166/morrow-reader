'use strict';
const fs = require('node:fs');
const path = require('node:path');
const { endpoint: doubaoEndpoint } = require('./doubao-session.cjs');
const adjacent = path.join(__dirname, 'translation-core.js');
const core = require(fs.existsSync(adjacent) ? adjacent : '../Sources/MorrowReader/Resources/translation-core.js');
const rows = {
  google: ['Google 翻译', 'googleWeb', core.providers.google.endpoint, '', 1],
  googleBrowser: ['Google 翻译 2', 'googleBrowser', 'https://translate-pa.googleapis.com/v1/translateHtml', '', 1],
  bing: ['Bing（微软翻译）', 'edge', core.providers.bing.endpoint, '', 1],
  doubao: ['豆包翻译', 'doubaoWeb', doubaoEndpoint, '', 1],
  doubaoVolc: [
    '豆包 · 火山翻译',
    'doubaoWeb',
    doubaoEndpoint,
    '',
    1,
  ],
  doubaoMicrosoft: [
    '豆包 · 微软翻译',
    'doubaoWeb',
    doubaoEndpoint,
    '',
    1,
  ],
  bilibili: ['哔哩哔哩翻译', 'chat', core.providers.bilibili.endpoint, core.providers.bilibili.model, 1],
  deepL: ['DeepL', 'deepL', 'https://api-free.deepl.com/v2'],
  deepLX: ['DeepLX', 'deepLX', ''],
  deepSeek: ['DeepSeek', 'chat', 'https://api.deepseek.com/v1', 'deepseek-chat'],
  openAIResponses: ['OpenAI Responses', 'responses', 'https://api.openai.com/v1', 'gpt-4o-mini'],
  gemini: ['Gemini', 'gemini', 'https://generativelanguage.googleapis.com', 'gemini-2.0-flash'],
  claude: ['Claude', 'anthropic', 'https://api.anthropic.com', 'claude-3-5-haiku-latest'],
  openAIChat: ['OpenAI Chat', 'chat', 'https://api.openai.com/v1', 'gpt-4o-mini'],
  qwenMT: ['Qwen MT', 'qwenMT', 'https://dashscope.aliyuncs.com/compatible-mode/v1', 'qwen-mt-turbo'],
  openRouter: ['OpenRouter', 'chat', 'https://openrouter.ai/api/v1'],
  caiyun: ['彩云小译', 'caiyun', 'https://api.interpreter.caiyunai.com/v1'],
  hyMT: ['混元翻译', 'hyMT', '', 'tencent/HY-MT1.5-1.8B'],
  transmart: ['腾讯交互翻译', 'transmart', ''],
  googleCloud: [
    'Google Cloud Translation',
    'googleCloud',
    'https://translation.googleapis.com/language/translate/v2',
  ],
  niuTrans: ['牛翻译', 'niuTrans', 'https://api.niutrans.com/NiuTransServer/translation'],
  volc: ['火山翻译', 'chat', 'https://ark.cn-beijing.volces.com/api/v3'],
  plaMo: ['PLaMo', 'chat', 'https://api.platform.preferredai.jp/v1', 'plamo-2.2-prime'],
  grok: ['Grok', 'chat', 'https://api.x.ai/v1', 'grok-3-mini'],
  glm: ['智谱 GLM', 'chat', 'https://open.bigmodel.cn/api/paas/v4', 'glm-4-flash'],
  yi: ['01.AI', 'chat', 'https://api.lingyiwanwu.com/v1', 'yi-lightning'],
  bailian: ['阿里云百炼', 'chat', 'https://dashscope.aliyuncs.com/compatible-mode/v1', 'qwen-plus'],
  baidu: ['百度翻译', 'baidu', 'https://fanyi-api.baidu.com/api/trans/vip/translate'],
  qianfan: ['百度千帆大模型', 'chat', 'https://qianfan.baidubce.com/v2'],
  tencent: ['腾讯翻译', 'tencent', 'https://tmt.tencentcloudapi.com'],
  hunyuan: ['腾讯混元大模型', 'chat', 'https://api.hunyuan.cloud.tencent.com/v1'],
  youdao: ['有道翻译', 'youdao', 'https://openapi.youdao.com/api'],
  youdaoAI: ['有道智云 AI 翻译', 'youdaoAI', 'https://openapi.youdao.com/proxy/http/llm-trans'],
  siliconFlow: ['硅基流动', 'chat', 'https://api.siliconflow.cn/v1'],
  azureOpenAI: ['Azure OpenAI', 'azureChat', ''],
  azureTranslator: ['Azure AI Translator', 'azureTranslator', 'https://api.cognitive.microsofttranslator.com'],
};
const providers = Object.fromEntries(
  Object.entries(rows).map(([id, [name, interfaceName, endpoint, model = '', builtIn = false]]) => {
    const usesModel = ['chat', 'responses', 'gemini', 'anthropic', 'azureChat', 'qwenMT', 'hyMT'].includes(
      interfaceName,
    );
    const requiresAccount = ['baidu', 'tencent', 'youdao', 'youdaoAI', 'transmart'].includes(interfaceName);
    const usesRegion = ['tencent', 'azureTranslator'].includes(id);
    const hasOptionalSecret = ['deepLX', 'transmart', 'hyMT'].includes(id);
    const signIn = interfaceName === 'doubaoWeb';
    const requiresSecret = !signIn && !['google', 'bing', 'bilibili'].includes(id) && !hasOptionalSecret;
    const allowsEndpoint = !builtIn;
    return [
      id,
      {
        name,
        interface: interfaceName,
        endpoint,
        model,
        builtIn: !!builtIn,
        usesModel,
        requiresAccount,
        usesRegion,
        allowsEndpoint,
        hasOptionalSecret,
        signIn,
        requiresSecret,
        isConfigurable: allowsEndpoint || usesModel || requiresSecret,
        maximumLength:
          core.providers[id]?.maximumLength ??
          (interfaceName === 'googleBrowser' ? 1800 : interfaceName === 'doubaoWeb' ? 4000 : 5000),
      },
    ];
  }),
);
const directions = {
  automaticToChinese: [null, 'zh'],
  chineseToEnglish: ['zh', 'en'],
  englishToChinese: ['en', 'zh'],
  automaticToEnglish: [null, 'en'],
};
module.exports = { providers, directions, core };
