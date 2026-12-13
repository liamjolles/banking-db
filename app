# Bank database app (Phase 3) - run with: streamlit run app.py
from datetime import date
from decimal import Decimal

import mysql.connector
import pandas as pd
import streamlit as st

DB = dict(host="127.0.0.1", user="root", password="BankDemo123!", database="bank")


class BankError(Exception):
    pass


# new DB connection
def get_conn():
    return mysql.connector.connect(**DB)


# run a SELECT, return rows as dicts
def query(sql, params=()):
    conn = get_conn()
    try:
        cur = conn.cursor(dictionary=True)
        cur.execute(sql, params)
        return cur.fetchall()
    finally:
        conn.close()


# next Txn_no for an account
def next_txn_no(cur, account_no):
    cur.execute("SELECT COALESCE(MAX(Txn_no), 0) + 1 FROM `TRANSACTION` WHERE Account_no = %s", (account_no,))
    return cur.fetchone()[0]


# Function 1: Open_account
def open_account(owner_ids, new_customer, branch_id, account_type, deposit):
    conn = get_conn()
    cur = conn.cursor()
    try:
        conn.start_transaction()
        owners = list(owner_ids)
        for cid in owners:
            cur.execute("SELECT 1 FROM CUSTOMER WHERE Customer_ID = %s", (cid,))
            if cur.fetchone() is None:
                raise BankError(f"Customer {cid} does not exist.")

        if new_customer:
            c = new_customer
            cur.execute(
                "INSERT INTO CUSTOMER (F_name, L_name, Street, City, State, Zip, Email, Date_of_birth) "
                "VALUES (%s, %s, %s, %s, %s, %s, %s, %s)",
                (c["F_name"], c["L_name"], c["Street"], c["City"], c["State"], c["Zip"], c["Email"] or None, c["Date_of_birth"]),
            )
            new_id = cur.lastrowid
            for phone in c["Phones"]:
                cur.execute("INSERT INTO CUSTOMER_PHONE (Customer_ID, Phone) VALUES (%s, %s)", (new_id, phone))
            owners.append(new_id)

        if not owners:
            raise BankError("An account needs at least one owner.")

        cur.execute("SELECT 1 FROM BRANCH WHERE Branch_ID = %s", (branch_id,))
        if cur.fetchone() is None:
            raise BankError(f"Branch {branch_id} does not exist.")

        cur.execute(
            "INSERT INTO ACCOUNT (Account_type, Balance, Status, Opened_date, Branch_ID) "
            "VALUES (%s, %s, 'Open', CURDATE(), %s)",
            (account_type, deposit, branch_id),
        )
        account_no = cur.lastrowid

        if deposit > 0:
            cur.execute(
                "INSERT INTO `TRANSACTION` (Account_no, Txn_no, Txn_type, Amount, `Timestamp`, Description) "
                "VALUES (%s, 1, 'Credit', %s, NOW(), 'Opening deposit')",
                (account_no, deposit),
            )

        for cid in owners:
            cur.execute("INSERT INTO OWNS (Customer_ID, Account_no) VALUES (%s, %s)", (cid, account_no))

        conn.commit()
        return account_no, owners
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


# Function 2: Transfer_money, all-or-nothing
def transfer_money(customer_id, from_acct, to_acct, amount):
    if amount <= 0:
        raise BankError("Amount must be greater than 0.")
    if from_acct == to_acct:
        raise BankError("Source and destination accounts must be different.")

    conn = get_conn()
    cur = conn.cursor(dictionary=True)
    try:
        conn.start_transaction()
        cur.execute("SELECT 1 FROM OWNS WHERE Customer_ID = %s AND Account_no = %s", (customer_id, from_acct))
        if cur.fetchone() is None:
            raise BankError(f"Customer {customer_id} does not own account {from_acct}.")

        # lock both rows so balances can't change mid-transfer
        cur.execute(
            "SELECT Account_no, Balance, Overdraft_limit, Status FROM ACCOUNT "
            "WHERE Account_no IN (%s, %s) FOR UPDATE",
            (from_acct, to_acct),
        )
        accts = {r["Account_no"]: r for r in cur.fetchall()}
        for a in (from_acct, to_acct):
            if a not in accts:
                raise BankError(f"Account {a} does not exist.")
            if accts[a]["Status"] != "Open":
                raise BankError(f"Account {a} is {accts[a]['Status']}, not Open.")

        src = accts[from_acct]
        if src["Balance"] - amount < -src["Overdraft_limit"]:
            conn.rollback()
            cur.execute(
                "INSERT INTO TRANSFER (Amount, Trans_date, Status, From_account, To_account) "
                "VALUES (%s, NOW(), 'Failed', %s, %s)",
                (amount, from_acct, to_acct),
            )
            conn.commit()
            raise BankError(
                f"Insufficient funds. Balance ${src['Balance']:,.2f} with overdraft limit "
                f"${src['Overdraft_limit']:,.2f}. Transfer #{cur.lastrowid} recorded as Failed."
            )

        cur.execute("UPDATE ACCOUNT SET Balance = Balance - %s WHERE Account_no = %s", (amount, from_acct))
        cur.execute("UPDATE ACCOUNT SET Balance = Balance + %s WHERE Account_no = %s", (amount, to_acct))
        cur.execute(
            "INSERT INTO TRANSFER (Amount, Trans_date, Status, From_account, To_account) "
            "VALUES (%s, NOW(), 'Completed', %s, %s)",
            (amount, from_acct, to_acct),
        )
        transfer_id = cur.lastrowid

        plain = conn.cursor()
        for acct, kind, desc in ((from_acct, "Debit", f"Transfer #{transfer_id} to {to_acct}"),
                                 (to_acct, "Credit", f"Transfer #{transfer_id} from {from_acct}")):
            plain.execute(
                "INSERT INTO `TRANSACTION` (Account_no, Txn_no, Txn_type, Amount, `Timestamp`, Description) "
                "VALUES (%s, %s, %s, %s, NOW(), %s)",
                (acct, next_txn_no(plain, acct), kind, amount, desc),
            )

        conn.commit()
        cur.execute("SELECT Balance FROM ACCOUNT WHERE Account_no = %s", (from_acct,))
        return transfer_id, cur.fetchone()["Balance"]
    except BankError:
        if conn.in_transaction:
            conn.rollback()
        raise
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


# Function 3: View_balance_and_transactions
def view_account(customer_id, account_no):
    if not query("SELECT 1 FROM OWNS WHERE Customer_ID = %s AND Account_no = %s", (customer_id, account_no)):
        raise BankError(f"Customer {customer_id} does not own account {account_no}.")
    acct = query("SELECT Account_type, Balance, Status FROM ACCOUNT WHERE Account_no = %s", (account_no,))[0]
    txns = query(
        "SELECT Txn_no, Txn_type, Amount, `Timestamp`, Description FROM `TRANSACTION` "
        "WHERE Account_no = %s ORDER BY `Timestamp` DESC, Txn_no DESC LIMIT 20",
        (account_no,),
    )
    return acct, txns


# ---------- UI ----------

st.set_page_config(page_title="Bank Database", page_icon="🏦", layout="wide")
st.title("🏦 Bank Database")

try:
    get_conn().close()
except mysql.connector.Error as e:
    st.error(f"Can't connect to MySQL: {e}")
    st.stop()

# sidebar: who owns what, handy for the demo
with st.sidebar:
    st.subheader("Customers & accounts")
    rows = query(
        "SELECT c.Customer_ID AS ID, CONCAT(c.F_name, ' ', c.L_name) AS Name, "
        "GROUP_CONCAT(o.Account_no ORDER BY o.Account_no SEPARATOR ', ') AS Accounts "
        "FROM CUSTOMER c LEFT JOIN OWNS o ON o.Customer_ID = c.Customer_ID "
        "GROUP BY c.Customer_ID ORDER BY c.Customer_ID"
    )
    st.dataframe(pd.DataFrame(rows), hide_index=True, width="stretch")

tab_open, tab_transfer, tab_view = st.tabs(["Open Account", "Transfer Money", "View Balance & Transactions"])

# tab 1: open account
with tab_open:
    st.subheader("Open a new account")
    customers = query("SELECT Customer_ID, F_name, L_name FROM CUSTOMER ORDER BY Customer_ID")
    branches = query("SELECT Branch_ID, Branch_name FROM BRANCH ORDER BY Branch_ID")

    owner_ids = st.multiselect(
        "Existing owner(s) (pick two or more for a joint account)",
        [c["Customer_ID"] for c in customers],
        format_func=lambda i: next(f"{i} - {c['F_name']} {c['L_name']}" for c in customers if c["Customer_ID"] == i),
    )
    add_new = st.checkbox("Register a new customer as an owner")
    new_customer = None
    if add_new:
        c1, c2, c3 = st.columns(3)
        f_name = c1.text_input("First name", max_chars=30)
        l_name = c2.text_input("Last name", max_chars=30)
        dob = c3.date_input("Date of birth", value=date(2000, 1, 1), min_value=date(1900, 1, 1), max_value=date.today())
        street = c1.text_input("Street", max_chars=50)
        city = c2.text_input("City", max_chars=30)
        state = c3.text_input("State (2 letters)", max_chars=2)
        zip_code = c1.text_input("ZIP (5 digits)", max_chars=5)
        email = c2.text_input("Email (optional)", max_chars=50)
        phones = c3.text_input("Phone(s), 10 digits, comma separated")
        new_customer = dict(F_name=f_name.strip(), L_name=l_name.strip(), Street=street.strip(), City=city.strip(),
                            State=state.strip().upper(), Zip=zip_code.strip(), Email=email.strip(), Date_of_birth=dob,
                            Phones=[p.strip() for p in phones.split(",") if p.strip()])

    c1, c2, c3 = st.columns(3)
    branch_id = c1.selectbox("Branch", [b["Branch_ID"] for b in branches],
                             format_func=lambda i: next(f"{i} - {b['Branch_name']}" for b in branches if b["Branch_ID"] == i))
    account_type = c2.selectbox("Account type", ["Checking", "Savings"])
    deposit = c3.number_input("Starting deposit ($)", min_value=0.0, step=50.0, format="%.2f")

    if st.button("Open account", type="primary"):
        try:
            if new_customer:
                nc = new_customer
                if not all([nc["F_name"], nc["L_name"], nc["Street"], nc["City"]]):
                    raise BankError("Fill in the new customer's name and address.")
                if len(nc["State"]) != 2 or not (nc["Zip"].isdigit() and len(nc["Zip"]) == 5):
                    raise BankError("State must be 2 letters and ZIP must be 5 digits.")
                if any(not (p.isdigit() and len(p) == 10) for p in nc["Phones"]):
                    raise BankError("Each phone number must be exactly 10 digits.")
            account_no, owners = open_account(owner_ids, new_customer, branch_id, account_type,
                                              Decimal(str(round(deposit, 2))))
            st.success(f"Opened {account_type} account **{account_no}** at branch {branch_id} "
                       f"for customer(s) {', '.join(map(str, owners))}.")
            st.dataframe(pd.DataFrame(query("SELECT * FROM ACCOUNT WHERE Account_no = %s", (account_no,))), hide_index=True)
        except (BankError, mysql.connector.Error) as e:
            st.error(str(e))

# tab 2: transfer money
with tab_transfer:
    st.subheader("Transfer money between accounts")
    c1, c2, c3, c4 = st.columns(4)
    t_cust = c1.number_input("Customer ID", min_value=1, step=1, key="t_cust")
    t_from = c2.number_input("From account", min_value=1, step=1, value=1001, key="t_from")
    t_to = c3.number_input("To account", min_value=1, step=1, value=1002, key="t_to")
    t_amt = c4.number_input("Amount ($)", min_value=0.0, step=10.0, format="%.2f", key="t_amt")

    if st.button("Transfer", type="primary"):
        try:
            tid, new_bal = transfer_money(int(t_cust), int(t_from), int(t_to), Decimal(str(round(t_amt, 2))))
            st.success(f"Transfer **#{tid}** completed. New balance of account {int(t_from)}: **${new_bal:,.2f}**")
        except (BankError, mysql.connector.Error) as e:
            st.error(str(e))

# tab 3: view balance and transactions
with tab_view:
    st.subheader("View balance and recent transactions")
    c1, c2 = st.columns(2)
    v_cust = c1.number_input("Customer ID", min_value=1, step=1, key="v_cust")
    v_acct = c2.number_input("Account number", min_value=1, step=1, value=1001, key="v_acct")

    if st.button("Show account", type="primary"):
        try:
            acct, txns = view_account(int(v_cust), int(v_acct))
            m1, m2, m3 = st.columns(3)
            m1.metric("Balance", f"${acct['Balance']:,.2f}")
            m2.metric("Type", acct["Account_type"])
            m3.metric("Status", acct["Status"])
            st.caption(f"Last {len(txns)} transactions, newest first")
            df = pd.DataFrame(txns)
            if not df.empty:
                df["Amount"] = df.apply(lambda r: f"{'-' if r['Txn_type'] == 'Debit' else '+'}${r['Amount']:,.2f}", axis=1)
            st.dataframe(df, hide_index=True, width="stretch")
        except (BankError, mysql.connector.Error) as e:
            st.error(str(e))
