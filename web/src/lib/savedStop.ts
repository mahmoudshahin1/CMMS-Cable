// The machine page says once that a stop was saved. Not in the address: the page is rebuilt when
// that changes, and a reload or the back button would say it again.
let saved = false
export const noteSavedStop = () => { saved = true }
export function takeSavedStop(): boolean { const was = saved; saved = false; return was }
