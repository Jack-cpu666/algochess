FROM python:3.12-slim AS build
RUN apt-get update && apt-get install -y --no-install-recommends g++ && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY Ember.cpp .
RUN g++ -O3 -std=c++17 Ember.cpp -o ember
FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY --from=build /app/ember .
COPY board_ui.py style.py server.py ZeroChess-Upload.ipynb zero-round-000000119.npz ./
COPY dist/index.html ./dist/index.html
ENV PORT=8080 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
CMD exec gunicorn --bind 0.0.0.0:$PORT --workers 1 --threads 4 --timeout 120 server:app
