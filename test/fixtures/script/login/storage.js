async function failedGet(key) {
  try {
    await tsumugi.login.get(key);
    return "unexpected success";
  } catch (error) {
    return error.code ?? error.name;
  }
}

export async function search() {
  const before = await tsumugi.login.get("access_token");
  const namespaced = await tsumugi.login.get("auth:token");
  const missing = await tsumugi.login.get("missing");
  const unlisted = await failedGet("unlisted");
  const nonString = await failedGet(42);
  const frozen = Object.isFrozen(tsumugi.login);
  await tsumugi.ui.openWebView("/token/login");
  const after = await tsumugi.login.get("access_token");
  return {
    items: [{id: "result", title: JSON.stringify({before, namespaced, missing, unlisted, nonString, frozen, after})}],
    hasMore: false,
  };
}
