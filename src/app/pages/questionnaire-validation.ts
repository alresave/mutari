/** Check that every questionnaire answer is an explicit finite value in range. */
export function hasCompleteAnswers(questions: readonly { id: number }[], answers: Record<number, unknown>): boolean {
  return questions.length === 64 && questions.every(question => {
    const value = answers[question.id];
    return typeof value === 'number' && Number.isFinite(value) && value >= 0 && value <= 1;
  });
}
