// export async function search() {}
/*
 * export async function search() {}
*/
const query = location.search;
const explore = 1;

const text = "// not a comment"; export function plain() {}
const template = `/* ${'//'} ${`nested /*`} \` still in template`;
export async function asynchronous() {}
export function* generator() {}
export async function *asyncGenerator() {}

export const first = call(1, nested = 2), second = [1, arrayItem = 2],
  third = { value: (1, objectItem = 2) }, afterString = ', stringItem = 2';
export let $value = 1, _next = 2;
export var trailing;
export const { destructured } = object;
export const { skipped } = object, afterDestructuring = 1;

const original = 1, renamed = 2, ignored = 3, quoted = 4;
export {
  original, // 行注释
  renamed /* 块注释 */ as alias,
  ignored as default,
  quoted as "quotedName, }",
};

export class IgnoredClass {}
export * from './other.js';
export /* 关键字之间的注释 */ function afterComment() {}

const regex = /[/*]/;
if (regex) /[/*]/.test(text);
export function afterRegex() {}
var beforeRegexStatement
/[/*]/.test(text);
async function checkAll(items) {
  for await (const item of items) /[/*]/.test(item);
}
export function afterRegexStatement() {}
/* 正则里的斜杠不能与这条注释的结束标记配对。 */
export const ratio = (4) / 2, regexBinding = /[/*,]/, afterRegexBinding = 1;
export const continuedRegex =
  /[)]/, afterContinuedRegex = 1;
