# The stop report goes by what its reader picks

Asked for on 2 January 2027: whoever pulls the report searches and picks what it holds (production: the machine, the shift,
the operator; maintenance: one person and how much he did, a shift and how much it did, mechanical or electrical), all the
choices together, then saves exactly that as Excel or PDF.

What the data holds: who reported or logged each stop, who started and finished each repair, the helpers, the waiting.
What it does not: the quantity produced by an operator (no screen records it), the shift of a breakdown (worked out from the
clock with today's shift times), maintenance work that did not stop a machine (the report is about stops),
the helpers of a fault from before it was handed to the other trade (the hand-over clears them), each helper's own hours, and which of an order's stops a helper was on when it was closed and opened again.

- [x] A. Database: `rpc_stop_events` also says who reported, who repaired, each with his own hours, who helped, when the repair began and how long it took; pages by `p_before`. Down file, SQL tests.
- [x] B. Web: the choices (department, machine, type, shift it began in, shift that finished it, who reported, who repaired, cause of an internal stop, open or finished, free search), each searchable with counts, combined, shown as chips that can be taken off; results by type, machine, shift, reporter and maintenance person.
- [ ] C. Web: Excel and PDF of exactly what was picked, the choices written at the top. Arabic reads right in the PDF.
- [ ] D. Mobile: the same choices, results, Excel and PDF.
- [ ] Each block reviewed on its own by a separate reviewer until it approves.
- [ ] Samples with made-up data; CI green.
