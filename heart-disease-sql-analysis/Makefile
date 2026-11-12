PYTHON ?= .venv/bin/python

.PHONY: setup db notebook test all clean

setup:            ## create a virtual environment and install dependencies
	python3 -m venv .venv
	$(PYTHON) -m pip install -r requirements.txt

db:               ## build data/heart.db from the raw CSV
	$(PYTHON) src/build_db.py

notebook: db      ## re-run the analysis notebook and regenerate all figures
	$(PYTHON) -m jupyter nbconvert --to notebook --execute --inplace notebooks/heart_disease_sql_analysis.ipynb

test:             ## run the test suite
	$(PYTHON) -m pytest -q

all: db test notebook

clean:
	rm -f data/heart.db
