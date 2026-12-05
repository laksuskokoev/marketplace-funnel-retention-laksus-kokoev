import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from src.analysis import load_events, funnel, retention, channel_metrics, weekly_cohorts

def test_users_and_monotone_funnel():
    data=load_events(); f=funnel(data)
    assert data.user_id.nunique()==8000
    assert f.users.is_monotonic_decreasing
    assert f.users.iloc[0]==8000

def test_retention_eligibility():
    r=retention(load_events())
    assert ((r.retention_rate>=0)&(r.retention_rate<=1)).all()
    assert r.eligible_users.is_monotonic_decreasing

def test_segment_totals():
    s=channel_metrics(load_events())
    assert s.users.sum()==8000
    assert (s.buyers<=s.users).all()

def test_cohorts():
    c=weekly_cohorts(load_events())
    assert c.users.sum()==8000
    assert ((c.W1_retention.dropna()>=0)&(c.W1_retention.dropna()<=1)).all()


def _events(rows):
    import pandas as pd
    data = pd.DataFrame(rows, columns=["user_id", "event_time", "event_name"])
    data["event_time"] = pd.to_datetime(data["event_time"])
    return data.assign(channel="organic", device="mobile", revenue=0.0)


def test_funnel_excludes_signups_with_incomplete_followup():
    data = _events([
        ("mature", "2026-10-01 10:00", "signup"),
        ("mature", "2026-10-01 10:01", "view_item"),
        ("recent", "2026-10-07 10:01", "signup"),
        ("recent", "2026-10-07 10:02", "view_item"),
    ])
    report = funnel(data, observation_end="2026-10-08 10:00")
    assert report.users.tolist() == [1, 1, 0, 0, 0]
    assert report.share_of_signups.iloc[1] == 1
    assert report.step_conversion.tail(2).isna().all()


def test_funnel_requires_strict_order_and_excludes_day_seven_boundary():
    data = _events([
        ("a", "2026-10-01 10:00", "signup"),
        ("a", "2026-10-01 10:01", "view_item"),
        ("a", "2026-10-01 10:01", "add_to_cart"),
        ("b", "2026-10-01 10:00", "signup"),
        ("b", "2026-10-01 10:01", "view_item"),
        ("b", "2026-10-01 10:02", "add_to_cart"),
        ("b", "2026-10-01 10:03", "begin_checkout"),
        ("b", "2026-10-08 10:00", "purchase"),
    ])
    assert funnel(data).users.tolist() == [2, 2, 1, 1, 0]


def test_funnel_with_no_mature_signup_has_undefined_rates():
    data = _events([("a", "2026-10-01 10:00", "signup")])
    report = funnel(data, observation_end="2026-10-02 10:00")
    assert report.users.eq(0).all()
    assert report.share_of_signups.isna().all()
    assert report.step_conversion.isna().all()
