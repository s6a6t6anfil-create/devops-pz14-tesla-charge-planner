FROM node:24-alpine AS tests
WORKDIR /app
COPY package.json ./
COPY src/ src/
COPY test/ test/
RUN node --test test/*.test.mjs

FROM node:24-alpine AS production
WORKDIR /app
ENV NODE_ENV=production HOST=0.0.0.0 PORT=3000
COPY --from=tests --chown=node:node /app/package.json ./
COPY --from=tests --chown=node:node /app/src/ ./src/
USER node
EXPOSE 3000
HEALTHCHECK --interval=15s --timeout=4s --start-period=5s --retries=3 CMD ["node","-e","fetch('http://127.0.0.1:3000/healthz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"]
CMD ["node","src/server.mjs"]
