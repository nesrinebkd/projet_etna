FROM node:20-alpine
WORKDIR /app

# Dependances d'abord : le cache Docker est reutilise tant que package.json ne change pas
COPY package*.json ./
RUN npm install --omit=dev

COPY . .

USER node
EXPOSE 3000
CMD ["node", "index.js"]
