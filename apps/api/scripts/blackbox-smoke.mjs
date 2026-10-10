import { randomUUID } from 'node:crypto';

const baseUrl = process.env.BLACKBOX_API_BASE_URL;
const bootstrapSecret = process.env.BLACKBOX_BOOTSTRAP_SECRET;
const allowRemote = process.env.BLACKBOX_ALLOW_REMOTE === 'YES';

if (!baseUrl || !bootstrapSecret) {
  console.error(
    'Set BLACKBOX_API_BASE_URL and BLACKBOX_BOOTSTRAP_SECRET.',
  );
  process.exit(2);
}

let apiUrl;
try {
  apiUrl = new URL(baseUrl);
} catch {
  console.error('BLACKBOX_API_BASE_URL must be an absolute URL.');
  process.exit(2);
}

const isLoopback = ['localhost', '127.0.0.1', '[::1]'].includes(apiUrl.hostname);
if (!isLoopback && (!allowRemote || apiUrl.protocol !== 'https:')) {
  console.error(
    'Remote targets require HTTPS and BLACKBOX_ALLOW_REMOTE=YES. Use an isolated staging environment.',
  );
  process.exit(2);
}

const root = `${apiUrl.origin}${apiUrl.pathname.replace(/\/$/, '')}/api/v1`;
const suffix = randomUUID().replaceAll('-', '').slice(0, 12);
const email = `blackbox-${suffix}@example.test`;
const password = `Blackbox-${randomUUID()}-Pass`;
const outletName = `Blackbox ${suffix}`;
const checks = [];

async function request(name, path, options = {}) {
  const headers = { accept: 'application/json' };
  if (options.body !== undefined) headers['content-type'] = 'application/json';
  if (options.token) headers.authorization = `Bearer ${options.token}`;
  const response = await fetch(`${root}${path}`, {
    method: options.method ?? 'GET',
    headers,
    ...(options.body === undefined
      ? {}
      : { body: JSON.stringify(options.body) }),
  });
  const text = await response.text();
  let body;
  try {
    body = text ? JSON.parse(text) : null;
  } catch {
    body = text;
  }
  const passed = response.status === options.status;
  checks.push({ name, passed });
  if (!passed) {
    throw new Error(
      `${name}: expected HTTP ${options.status}, got ${response.status}`,
    );
  }
  return body;
}

function check(name, passed) {
  checks.push({ name, passed: Boolean(passed) });
  if (!passed) throw new Error(`${name}: response did not match expectation`);
}

async function main() {
  const health = await request('Health endpoint responds', '/health', {
    status: 200,
  });
  check('Health payload identifies the API', health?.service === 'hallo-kafein-api');

  await request('Bootstrap rejects a short secret', '/auth/bootstrap', {
    method: 'POST',
    status: 400,
    body: {
      bootstrapSecret: 'short',
      outletName,
      ownerName: 'Black-box Owner',
      email,
      password,
    },
  });

  const boot = await request('Bootstrap creates the first outlet', '/auth/bootstrap', {
    method: 'POST',
    status: 201,
    body: {
      bootstrapSecret,
      outletName,
      ownerName: 'Black-box Owner',
      email,
      password,
    },
  });
  check('Bootstrap returns an access token', typeof boot?.accessToken === 'string');
  check('Bootstrap session identifies the new outlet', boot?.user?.outletName === outletName);
  const bootToken = boot.accessToken;

  await request('Session restore requires a valid token', '/auth/session', {
    token: bootToken,
    status: 200,
  });
  await request('Protected menu rejects anonymous callers', '/menu', {
    status: 401,
  });
  const menu = await request('Authenticated session reads its menu', '/menu', {
    token: bootToken,
    status: 200,
  });
  check('Bootstrap seeded an active menu', Array.isArray(menu) && menu.length > 0);

  const login = await request('Owner can log in with the created password', '/auth/login', {
    method: 'POST',
    status: 201,
    body: { email, password },
  });
  check('Owner login starts in Barista mode', login?.user?.role === 'BARISTA');
  check('Login identity has Owner account role', login?.user?.accountRole === 'OWNER');
  const token = login.accessToken;

  await request('Bootstrap is closed after the first account', '/auth/bootstrap', {
    method: 'POST',
    status: 409,
    body: {
      bootstrapSecret,
      outletName: `Other ${suffix}`,
      ownerName: 'Second Owner',
      email: `other-${suffix}@example.test`,
      password,
    },
  });

  await request('Order API rejects an injected outlet identifier', '/orders', {
    method: 'POST',
    token,
    status: 400,
    body: {
      idempotencyKey: `invalid-${suffix}`,
      createdAt: new Date().toISOString(),
      paymentMethod: 'CASH',
      outletId: 'attacker-controlled',
      lines: [{ productId: 'aren-latte', quantity: 1 }],
    },
  });

  const orderInput = {
    idempotencyKey: `order-${suffix}`,
    createdAt: new Date().toISOString(),
    paymentMethod: 'CASH',
    amountReceived: 40000,
    lines: [
      {
        productId: 'aren-latte',
        quantity: 1,
        modifierIds: ['iced', 'fresh-milk'],
      },
    ],
  };
  const order = await request('Server accepts a valid cash order', '/orders', {
    method: 'POST',
    token,
    status: 201,
    body: orderInput,
  });
  check(
    'Server calculates price, tax, and change',
    order?.subtotal === 28000 &&
      order?.tax === 3080 &&
      order?.total === 31080 &&
      order?.change === 8920,
  );

  const retriedOrder = await request('Retrying an order returns success', '/orders', {
    method: 'POST',
    token,
    status: 201,
    body: orderInput,
  });
  check('Order retry does not create a second order', retriedOrder?.id === order?.id);

  await request('Forged client prices are rejected', '/orders', {
    method: 'POST',
    token,
    status: 409,
    body: {
      ...orderInput,
      idempotencyKey: `forged-${suffix}`,
      total: 1,
      lines: [
        {
          ...orderInput.lines[0],
          unitPrice: 1,
          total: 1,
        },
      ],
    },
  });

  const orders = await request('Orders are listed for the signed-in outlet', '/orders', {
    token,
    status: 200,
  });
  check(
    'Order list contains the one persisted order',
    orders?.orders?.length === 1 && orders.orders[0].id === order?.id,
  );
  await request('Unknown order fulfillment is rejected', '/orders/missing-order/fulfillment', {
    method: 'PATCH',
    token,
    status: 404,
    body: { fulfillmentStatus: 'COMPLETED' },
  });

  const item = await request('Owner can add a material with opening stock', '/inventory/items', {
    method: 'POST',
    token,
    status: 201,
    body: {
      name: `Beans ${suffix}`,
      baseUnit: 'GRAM',
      category: 'Biji kopi',
      initialStock: 250,
      initialUnitCost: 2,
      reorderLevel: 50,
    },
  });
  check(
    'New material has opening quantity and cost',
    Number(item?.onHand) === 250 && Number(item?.averageUnitCost) === 2,
  );

  const receiptKey = `receipt-${suffix}`;
  const receiptBody = {
    idempotencyKey: receiptKey,
    reference: `Invoice ${suffix}`,
    lines: [{ inventoryItemId: item.id, quantity: 50, totalCost: 130 }],
  };
  const receipt = await request('Manual stock receipt is accepted', '/inventory/receipts/manual', {
    method: 'POST',
    token,
    status: 201,
    body: receiptBody,
  });
  const repeatedReceipt = await request('Receipt retry is idempotent', '/inventory/receipts/manual', {
    method: 'POST',
    token,
    status: 201,
    body: receiptBody,
  });
  check(
    'Receipt retry returns the same movement',
    receipt?.movements?.[0]?.id === repeatedReceipt?.movements?.[0]?.id,
  );

  const adjusted = await request(
    'Stock adjustment is accepted',
    `/inventory/items/${item.id}/adjustments`,
    {
      method: 'POST',
      token,
      status: 201,
      body: {
        idempotencyKey: `adjust-${suffix}`,
        quantityDelta: -10,
        reason: 'Black-box count correction',
      },
    },
  );
  check('Adjustment response includes a movement', Boolean(adjusted?.id));

  const items = await request('Inventory is readable after mutations', '/inventory/items', {
    token,
    status: 200,
  });
  const updatedItem = items.find((candidate) => candidate.id === item.id);
  check(
    'Stock ledger updates inventory balance',
    Number(updatedItem?.onHand) === 290 && Number(updatedItem?.reorderLevel) === 50,
  );
  const movements = await request('Stock history is readable', `/inventory/movements?inventoryItemId=${encodeURIComponent(item.id)}`, {
    token,
    status: 200,
  });
  check(
    'Stock history includes receipt and adjustment',
    movements.some((entry) => entry.kind === 'RECEIPT') &&
      movements.some((entry) => entry.kind === 'ADJUSTMENT'),
  );

  await request('Logout revokes the session', '/auth/logout', {
    method: 'POST',
    token,
    status: 201,
  });
  await request('Revoked token cannot restore session', '/auth/session', {
    token,
    status: 401,
  });

  const failed = checks.filter((entry) => !entry.passed);
  console.log('Owner-mode PIN unlock is not covered: bootstrap does not issue an Owner PIN.');
  console.log(`Black-box HTTP checks: ${checks.length - failed.length}/${checks.length} passed.`);
  for (const entry of checks) console.log(`${entry.passed ? 'PASS' : 'FAIL'} ${entry.name}`);
  if (failed.length) process.exitCode = 1;
}

main().catch((error) => {
  console.error(`Black-box smoke test failed: ${error.message}`);
  const failed = checks.filter((entry) => !entry.passed);
  console.error(`Completed checks: ${checks.length}; failed: ${failed.length}.`);
  for (const entry of checks) console.error(`${entry.passed ? 'PASS' : 'FAIL'} ${entry.name}`);
  process.exitCode = 1;
});
