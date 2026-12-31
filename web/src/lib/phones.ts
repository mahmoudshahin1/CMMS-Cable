// Mobile numbers typed one per line (or separated by commas); the server checks each.
export const parseNumbers = (text: string): string[] =>
  text.split(/[\n,،;]+/).map((n) => n.trim()).filter(Boolean)
