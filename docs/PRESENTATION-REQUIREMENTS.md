# Presentation Requirements (CS340 Operating Systems, AY 2026–2027)

> **Source**: the course PDF "Presentation Instruction". This file restates it for the group; the original English
> wording is in `2609_CS340_presentation_instruction.txt` in the course folder (not found on this machine — check
> this file line by line once it turns up).
>
> **Hard language constraint**: the presentation and the Q&A are **entirely in English**.

---

## 0. In One Line

Five minutes to explain one operating-systems research paper, plus two minutes of Q&A; all four members must speak;
the deck (PPT or PDF) must carry page numbers; everything in English.

---

## 1. Hard Constraints

| Item | Requirement | Consequence of missing it |
|---|---|---|
| Duration | **5 min presentation + 2 min Q&A** (7 min per group) | overrunning squeezes out the conclusion and hits Presentation Efficiency (25%) directly |
| Medium | PPT or PDF, **with page numbers** | when Q&A asks "that figure on which page", you cannot locate it |
| Participation | **every member must speak** | a student who does not take part gets **no credit** for this item |
| Language | English for both the talk and the Q&A | — |
| Technical prep | verify live demos, terminal recordings and VM examples in advance; test HDMI and the USB stick beforehand | a failure on stage costs Presentation Efficiency |

> The original specifically notes that OS papers often need code fragments or architecture diagrams, so **all
> multimedia must be tested before the presentation**.

---

## 2. The Five-Minute Structure

| Time | Segment | Questions it must answer | Main criterion |
|---:|---|---|---|
| 1:00 | Introduction and problem statement | Which concrete OS challenge is this? Where is the bottleneck / reliability issue / security hole? What is the paper's core claim? | Systems Context 10% |
| 1:00 | Technical approach and research path | What does the architecture or framework look like (show a figure)? Where does the data come from (kernel instrumentation / tracing / benchmark)? Why design it this way rather than otherwise? | Technical Accuracy 25% |
| 1:30 | Main findings and results | Quantitative results (throughput, latency, overhead)? How does it compare with the baseline? How would this change the way the system is built or tuned? **Figures are mandatory** | Technical Accuracy 25% |
| 1:00 | Critical analysis and limitations | Does it still hold at production scale? Can it integrate with hardware / kernel versions / legacy software? Security impact? Can others reproduce it? | Analytical Depth 25% |
| 0:30 | Conclusion and impact | One-sentence takeaway; the link to current OS design or emerging hardware trends | Systems Context 10% |

The arithmetic: 1 + 1 + 1.5 + 1 + 0.5 = 5 minutes. **The results segment is the longest**, because it carries both
Technical Accuracy and the persuasiveness of the talk.

---

## 3. Grading Criteria

| Criterion | Weight | How to score |
|---|---:|---|
| Technical Accuracy | **25%** | OS concepts used correctly, architecture described accurately, terminology appropriate (do not conflate process/thread or mutex/semaphore) |
| Analytical Depth | **25%** | Critically evaluate engineering trade-offs; judge whether the empirical method holds up in a systems context; think genuinely about limitations instead of reciting a disclaimer |
| Presentation Efficiency | **25%** | stay within 5 minutes; an academic presentation's logical flow within those 5 minutes; effective figures (architecture, performance); **clear primary vs secondary** |
| Q&A Competence | **15%** | answer accurately; explain technical detail under pressure; engage with follow-up questions |
| Systems Context | **10%** | convey the practical significance for modern OSes, the link to industry trends, and implementation feasibility |

**25 / 25 / 25 — three equal blocks**: content and delivery weigh the same. Spending all five minutes stacking up
results with no critical analysis is volunteering to give away 25%.

---

## 4. Segment by Segment

### 4.1 Introduction and Problem Statement (1 min)

Three things must all be there: **systems context** (which OS challenge) → **concrete motivation** (performance
bottleneck / reliability problem / security hole) → **claim statement** (the paper's core contribution to OS).

Do not open with "this paper proposes a new method"; lead with the tension and the cost.

### 4.2 Technical Approach and Research Path (1 min)

- **System architecture / framework design**: a figure is mandatory. Architecture diagrams, syscall flows and
  experiment workflows all count.
- **How data was collected**: state whether it is kernel instrumentation, tracing and profiling, or a benchmark
  suite — this determines the credibility boundary of the results.
- **Key engineering decisions**: why this architecture and not another. This is where Analytical Depth is earned
  early.

### 4.3 Main Findings and Results (1.5 min)

- Quantitative results must land on the quantities systems engineering cares about: throughput, latency, overhead
  reduction.
- A **comparison against the baseline** is mandatory; a lone absolute number means nothing.
- Must answer "what it means in practice": how this changes the way an OS is built or tuned.
- **Figures before prose lists.**

### 4.4 Critical Analysis and Limitations (1 min)

The original lists four mandatory directions; missing one loses a share of the marks:

1. **Scalability concerns**: does it still hold under many cores, high load, production scale?
2. **Compatibility**: the integration cost with hardware architectures, kernel versions, legacy software.
3. **Security impact**: the attack surface or protection gaps the method introduces.
4. **Reproducibility**: can other systems researchers implement it easily?

This section is not "our study has limitations" and done — it must give **concrete conditions**: under which
configuration it fails, and what failure looks like.

### 4.5 Conclusion and Impact (0.5 min)

- **One-sentence takeaway**, for systems practitioners.
- The link to current OS design or emerging hardware trends (new interconnects, heterogeneous cores, persistent
  memory).

---

## 5. Academic Integrity

The course sets four explicit limits here:

1. Directly quoted paper content should be **kept to a minimum** and **attributed**.
2. **All architectural interpretation and analysis must be your own.**
3. **Generated content must not be used without critical evaluation**; if generated content is used, the evaluation
   must be visible.
4. **Any external resource used to understand the technical background must be cited.**

Practical suggestions: redraw figures yourself and mark them "adapted from [x]"; cite page or table numbers for
quoted numbers; for AI-assisted scripts or figures, state in the notes which parts and how they were verified.

---

## 6. Terminology to Use on Stage

The presentation is in English; use these terms directly rather than translating on the fly.

| Concept | Term to use |
|---|---|
| deadlock | deadlock |
| data race | data race |
| critical section | critical section |
| reentrant lock | reentrant lock |
| mutex / read-write lock | mutex / RWMutex |
| race condition | race condition |
| message passing | message passing |
| shared memory | shared memory |
| non-blocking bug | non-blocking bug |
| kernel instrumentation | kernel instrumentation |
| tracing and profiling | tracing and profiling |
| benchmark suite | benchmark suite |
| throughput / latency / overhead | throughput / latency / overhead |
| baseline | baseline |
| scalability | scalability |
| reproducibility | reproducibility |
| minimal reproduction body | minimal reproduction |
| engineering trade-off | engineering trade-off |

---

## 7. Pre-Submission Self-Check

- [ ] the deck (PPT/PDF) has page numbers
- [ ] total duration measured at ≤ 5:00 (including slide changes)
- [ ] all four members have a speaking segment, each written into the notes
- [ ] the Q&A has been rehearsed for 2 minutes, with answers ready for "did you do X / why not" follow-ups
- [ ] at least one architecture figure and one performance figure, and neither is a screenshot of the paper's own
- [ ] each of the four critical-analysis questions (scalability / compatibility / security / reproducibility) has
      concrete conditions
- [ ] every citation is attributed
- [ ] the on-site equipment (HDMI, USB stick, screen recording) has been tried in the classroom or on the same model
