#[test]
fn test_portsmouth() {
    let loc_va = parabola::location::find_city("portsmouth va").unwrap();
    println!("VA match: {}, {}, {}, pop: {}", loc_va.name, loc_va.admin1_code, loc_va.country_code, loc_va.population);
    assert_eq!(loc_va.admin1_code, "VA");

    let loc_uk = parabola::location::find_city("portsmouth uk").unwrap();
    println!("UK match: {}, {}, {}, pop: {}", loc_uk.name, loc_uk.admin1_code, loc_uk.country_code, loc_uk.population);
    assert_eq!(loc_uk.country_code, "GB");

    let loc_nh = parabola::location::find_city("portsmouth nh").unwrap();
    println!("NH match: {}, {}, {}, pop: {}", loc_nh.name, loc_nh.admin1_code, loc_nh.country_code, loc_nh.population);
    assert_eq!(loc_nh.admin1_code, "NH");
}
