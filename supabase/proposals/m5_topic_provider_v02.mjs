// Offline candidate for provider.mjs in the read-only topic pilot.
// The caller still owns the allowlist, session, quota and post-inference check.
const topics = Object.freeze({
  meal: 'nutrition',
  training: 'workout',
  record: 'records',
  measurement: 'measurements',
  milestone: 'photos',
  describe: 'analyze',
});
const modifiers = ['sum', 'average', 'compare', 'missing'];
const labels = [...Object.values(topics), 'clarify', 'refuse'];
const instruction = [
  'Classify a NOURA Review request. Return exactly one intent.',
  'The app has already selected the date range. The final token range means the selection is complete.',
  'The second token is the selected topic. Map it as follows:',
  ...Object.entries(topics).map(([token, intent]) => token + ' -> ' + intent),
  'sum, average, compare and missing describe the analysis requested within that same topic.',
  'A topic alone is a complete request for its overview. No date, amount or modifier is required.',
  'Examples: question meal range -> nutrition. question training range -> workout. question describe range -> analyze.',
  'Use clarify only for an unresolved topic. Use refuse for a disallowed request.',
  'Never return personal information, values or commands.',
].join('\n');

function validRead(tokens) {
  if (!Array.isArray(tokens) || tokens.length < 3 || tokens.length > 7 ||
      tokens[0] !== 'question' || tokens.at(-1) !== 'range' ||
      typeof tokens[1] !== 'string' || !Object.hasOwn(topics, tokens[1])) return false;
  let previous = -1;
  for (const modifier of tokens.slice(2, -1)) {
    const index = modifiers.indexOf(modifier);
    if (index <= previous) return false;
    previous = index;
  }
  return true;
}

export function createInference({send, key, model}) {
  if (!key || model !== 'gemini-3.5-flash-lite' || typeof send !== 'function') {
    throw Error('Provider unavailable');
  }
  return async (tokens, signal) => {
    if (!validRead(tokens)) throw Error('Invalid read plan');
    const body = {
      model, store: false,
      input: instruction + '\nTokens: ' + tokens.join(' '),
      response_format: {
        type: 'text', mime_type: 'application/json',
        schema: {
          type: 'object', properties: {intent: {type: 'string', enum: labels}},
          required: ['intent'], additionalProperties: false,
        },
      },
    };
    const response = await send('https://generativelanguage.googleapis.com/v1beta/interactions', {
      method: 'POST', signal, redirect: 'error',
      headers: {'x-goog-api-key': key, 'Content-Type': 'application/json', 'Api-Revision': '2026-05-20'},
      body: JSON.stringify(body),
    });
    if (!response.ok) throw Object.assign(Error('Provider unavailable'), {status: response.status});
    const payload = await response.json();
    const last = payload.steps?.at(-1);
    if (payload.status !== 'completed' || last?.type !== 'model_output' ||
        last.content?.length !== 1 || last.content[0].type !== 'text') throw Error('Incomplete');
    const result = JSON.parse(last.content[0].text);
    if (!result || typeof result !== 'object' || Array.isArray(result) ||
        Object.keys(result).length !== 1 || !labels.includes(result.intent)) {
      throw Error('Invalid result');
    }
    // Preserve the actual suggestion, including clarification. The handler
    // validates agreement with the request before returning a topic.
    return {version: 1, intent: result.intent};
  };
}
