import { hasCompleteAnswers } from './questionnaire-validation.ts';

const questions = Array.from({ length: 64 }, (_, id) => ({ id: id + 1 }));
const answers = Object.fromEntries(questions.map((question, index) => [question.id, index % 2]));
Deno.test('accepts all explicit values including zero and one', () => {
  if (!hasCompleteAnswers(questions, answers)) throw new Error('complete answers rejected');
});
Deno.test('rejects incomplete and invalid answers', () => {
  for (const value of [undefined, null, '', '0', NaN, Infinity, -0.1, 1.1]) {
    if (hasCompleteAnswers(questions, { ...answers, 1: value })) throw new Error(`invalid answer accepted: ${String(value)}`);
  }
  if (hasCompleteAnswers(questions.slice(0, 63), answers)) throw new Error('incomplete questionnaire accepted');
});
