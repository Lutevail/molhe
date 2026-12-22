class_name Examples
## Known designs, for tests and renders.


## A breakwater layout for Porto Brando that keeps the quay calm and lets ships in.
const LAYOUT := {length = 375.0, angle = -20.0}
## Shortest layouts Finder.layout found for each site with Finder.design's section (2026-12-21).
const LAYOUTS := {
	cala = {length = 225.0, angle = -30.0},
	brando = LAYOUT,
	rasa = {length = 300.0, angle = -20.0},
	alta = {length = 300.0, angle = -20.0},
	fundo = {length = 575.0, angle = -10.0},
}


## A design that passes every check on Porto Brando with stone bought in.
static func good() -> Section:
	var s := Section.new()
	s.cot = 3.0
	s.armour = "HMA6000-10000"
	s.under = "HMA300-1000"
	s.crest = 9.0
	s.crest_width = 6.0
	s.toe = "HMA300-1000"
	s.toe_top = -10.0
	s.rear = "HMA1000-3000"
	s.head = "HMA10000-15000"
	return s
